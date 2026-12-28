import AppKit
import Carbon.HIToolbox
import CoreVideo
import HideFromShareCore
import QuartzCore

extension NSWindow.StyleMask {
    static let standardAppWindow: Self = [.titled, .closable, .miniaturizable, .resizable]
}

extension NSWindow {
    func restoreAndFocus() {
        if isMiniaturized { deminiaturize(nil) }
        makeKeyAndOrderFront(nil)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

struct DisplayChoice: Equatable, Identifiable {
    let id: CGDirectDisplayID
    let name: String
    let bounds: CGRect
    let scale: CGFloat

    #if DEBUG
    init(id: CGDirectDisplayID, name: String, bounds: CGRect) {
        self.id = id
        self.name = name
        self.bounds = bounds
        self.scale = 1
    }
    #endif

    init(_ screen: NSScreen) {
        id = screen.displayID
        name = screen.localizedName
        bounds = CGDisplayBounds(id)
        scale = screen.backingScaleFactor
    }
}

@MainActor
final class VideoSurface: NSView {
    private var current: CVPixelBuffer?
    override var isOpaque: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.contentsGravity = .resizeAspect
        layer?.masksToBounds = true
        layerContentsRedrawPolicy = .never
    }
    required init?(coder: NSCoder) { fatalError() }

    func paint(_ frame: FilteredFrame?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        current = frame?.buffer
        if let current, let surface = CVPixelBufferGetIOSurface(current) {
            layer?.contents = surface.takeUnretainedValue()
        } else {
            layer?.contents = nil
        }
        CATransaction.commit()
        if frame == nil { CATransaction.flush() }
    }
}

@MainActor
final class OutputWindow: NSObject, NSWindowDelegate {
    private var strings: AppStrings
    private(set) var window: NSWindow?
    private var view: VideoSurface?
    private(set) var target: Destination?
    var didClose: (() -> Void)?

    init(strings: AppStrings = AppStrings()) {
        self.strings = strings
        super.init()
    }

    func updateLanguage(_ strings: AppStrings) {
        self.strings = strings
        window?.title = target == .window ? strings.shareWindowTitle : AppBrand.name + " — HDMI"
        view?.setAccessibilityLabel(strings[.sharedView])
    }

    func open(source: DisplayChoice, target: Destination) -> Bool {
        guard let display = NSScreen.screens.first(where: { $0.displayID == source.id }) else { return false }
        // A minimized window is still the exact window selected in a meeting.
        // Filter changes must not replace it or restore it behind the user's back.
        if self.target == target, window != nil { return true }
        close()
        let w: NSWindow
        switch target {
        case .window:
            let limit = display.visibleFrame
            let ratio = source.bounds.width / source.bounds.height
            let width = min(limit.width * 0.7, limit.height * 0.69 * ratio, 1100)
            let size = CGSize(width: width, height: width / ratio)
            let rect = CGRect(x: limit.midX - size.width / 2, y: limit.midY - size.height / 2,
                              width: size.width, height: size.height)
            w = NSWindow(contentRect: rect, styleMask: .standardAppWindow,
                         backing: .buffered, defer: false)
            // VideoSurface keeps the image aspect ratio at any window size.
            w.contentMinSize = CGSize(width: 320, height: 180)
            w.collectionBehavior = [.managed, .fullScreenPrimary]
            w.titlebarSeparatorStyle = .none
            w.tabbingMode = .disallowed
        case .external(let id):
            guard id != source.id, let screen = NSScreen.screens.first(where: { $0.displayID == id }),
                  CGDisplayIsInMirrorSet(id) == 0, CGDisplayIsInMirrorSet(source.id) == 0 else { return false }
            w = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.canHide = false
            w.animationBehavior = .none
            w.hasShadow = false
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.level = .screenSaver
            w.isMovable = false
            w.setFrame(screen.frame, display: false)
        }
        w.title = target == .window ? strings.shareWindowTitle : AppBrand.name + " — HDMI"
        w.delegate = self
        w.isReleasedWhenClosed = false
        w.isRestorable = false
        w.hidesOnDeactivate = false
        w.backgroundColor = .black
        w.isOpaque = true
        let surface = VideoSurface(frame: CGRect(origin: .zero, size: w.contentLayoutRect.size))
        surface.setAccessibilityLabel(strings[.sharedView])
        w.contentView = surface
        window = w
        self.target = target
        self.view = surface
        if target == .window { w.makeKeyAndOrderFront(nil) }
        else { w.orderFrontRegardless() }
        return true
    }

    func refitExternal() {
        guard case let .external(id) = target, let screen = NSScreen.screens.first(where: { $0.displayID == id }) else { return }
        window?.setFrame(screen.frame, display: true)
        window?.orderFrontRegardless()
    }

    func bringForward() {
        if target == .window { window?.restoreAndFocus() }
    }

    func render(_ frame: FilteredFrame?) { view?.paint(frame) }

    func close() {
        render(nil)
        window?.delegate = nil
        window?.close()
        window = nil
        view = nil
        target = nil
    }

    func windowWillClose(_ notification: Notification) {
        guard (notification.object as? NSWindow) === window else { return }
        // Do not call back into NSWindow.close while AppKit is closing it.
        view?.paint(nil)
        window?.delegate = nil
        window = nil
        view = nil
        target = nil
        didClose?()
    }
}

/// Register just the emergency key, only during an active session. This
/// avoids global input observation and Accessibility permission.
@MainActor
final class BlackoutKey {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let identifier = EventHotKeyID(signature: 0x4741524D, id: 1)
    var action: (() -> Void)?

    func register() -> Bool {
        if hotKey != nil { return true }
        let target = GetApplicationEventTarget()
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(target, { _, event, pointer in
            guard let pointer, let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                  key.signature == 0x4741524D, key.id == 1 else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<BlackoutKey>.fromOpaque(pointer).takeUnretainedValue()
            MainActor.assumeIsolated { owner.action?() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return false }
        let flags = UInt32(controlKey | optionKey | cmdKey)
        guard RegisterEventHotKey(UInt32(kVK_ANSI_B), flags, identifier, target, 0, &hotKey) == noErr else {
            unregister()
            return false
        }
        return true
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }
}
