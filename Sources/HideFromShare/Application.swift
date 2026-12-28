import AppKit
import HideFromShareCore
import SwiftUI

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model: Model
    private var strings: AppStrings { model.strings }
    private lazy var status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var controls: NSWindow?

    init(model: Model) {
        self.model = model
        super.init()
        model.languageChanged = { [weak self] in
            self?.installMenu()
            self?.refreshStatus()
        }
        model.showPanel = { [weak self] in self?.open() }
        model.dismissPanel = { [weak self] in self?.controls?.performClose(nil) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        model.observe()
        model.phaseChanged = { [weak self] _ in
            self?.refreshStatus()
            self?.keepControlsAccessible()
        }
        status.button?.target = self
        status.button?.action = #selector(statusClicked)
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        refreshStatus()
        open()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        open()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { model.stop() }

    private func quitItem() -> NSMenuItem {
        let item = NSMenuItem(title: strings.format(.quitApp, AppBrand.name), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.target = NSApp
        return item
    }

    func installMenu() {
        let main = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let item = NSMenuItem()
            let menu = NSMenu(title: title)
            item.submenu = menu
            main.addItem(item)
            return menu
        }

        let app = submenu(AppBrand.name)
        app.addItem(withTitle: strings.format(.hideApp, AppBrand.name), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = app.addItem(withTitle: strings[.hideOthers], action: #selector(NSApplication.hideOtherApplications(_:)),
                                 keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: strings[.showAll], action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(quitItem())

        let file = submenu(strings[.file])
        file.addItem(withTitle: strings.format(.openApp, AppBrand.name), action: #selector(open), keyEquivalent: "0").target = self
        file.addItem(withTitle: strings[.closeWindow], action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let edit = submenu(strings[.edit])
        for (title, selector, key) in [
            (strings[.undo], "undo:", "z"), (strings[.cut], "cut:", "x"), (strings[.copy], "copy:", "c"),
            (strings[.paste], "paste:", "v"), (strings[.selectAll], "selectAll:", "a")
        ] {
            edit.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }

        let view = submenu(strings[.view])
        let fullScreen = view.addItem(withTitle: strings[.fullScreen], action: #selector(NSWindow.toggleFullScreen(_:)),
                                      keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.command, .control]

        let window = submenu(strings[.window])
        window.addItem(withTitle: strings[.minimize], action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: strings[.zoom], action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(.separator())
        window.addItem(withTitle: strings[.bringToFront], action: #selector(NSApplication.arrangeInFront(_:)),
                       keyEquivalent: "")
        NSApp.mainMenu = main
        NSApp.windowsMenu = window
    }

    private func refreshStatus() {
        let icon: String
        let hint: String
        switch model.phase {
        case .idle: icon = "rectangle.slash"; hint = strings[.statusIdle]
        case .permission: icon = "rectangle.slash"; hint = strings[.statusPermission]
        case .preparing: icon = "rectangle.slash.fill"; hint = strings[.statusPreparing]
        case .ready: icon = "lock.display"; hint = strings[.statusReady]
        case .blackout: icon = "rectangle.fill"; hint = strings[.statusBlackout]
        case .error: icon = "exclamationmark.triangle"; hint = strings[.statusError]
        }
        let label = AppBrand.name + " · " + hint
        let image = NSImage(systemSymbolName: icon, accessibilityDescription: label)
        image?.isTemplate = true
        status.button?.image = image
        status.button?.toolTip = label
        status.button?.setAccessibilityLabel(label)
    }

    @objc private func statusClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            if model.phase.canBlock { model.blackout() }
            else if let button = status.button {
                contextMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY), in: button)
            }
        } else {
            open()
        }
    }

    func contextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: strings.format(.openApp, AppBrand.name), action: #selector(open), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(quitItem())
        return menu
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === controls { controls = nil }
    }

    @objc private func open() { presentControls() }

    // A saved position can be on the projector now covered by our output.
    // Keep the emergency controls reachable without uncovering that desktop.
    private func keepControlsAccessible() {
        guard let target = model.activeExternalID, let controls,
              !controls.styleMask.contains(.fullScreen),
              let projector = NSScreen.screens.first(where: { $0.displayID == target }),
              let source = NSScreen.screens.first(where: { $0.displayID == model.sourceID }),
              let frame = Self.relocatedControls(controls.frame, coveredBy: projector.frame,
                                                 available: source.visibleFrame) else { return }
        controls.setFrame(frame, display: controls.isVisible)
    }

    static func relocatedControls(_ frame: CGRect, coveredBy output: CGRect, available: CGRect) -> CGRect? {
        guard !available.isEmpty, output.contains(CGPoint(x: frame.midX, y: frame.midY)) else { return nil }
        let width = min(frame.width, available.width), height = min(frame.height, available.height)
        return CGRect(x: floor(available.midX - width / 2), y: floor(available.midY - height / 2),
                      width: width, height: height)
    }

    /// All launch paths share one normal window, including when it is in
    /// the Dock. Restoring it must not reset an in-progress app search.
    @discardableResult
    func presentControls() -> NSWindow {
        NSApp.activate(ignoringOtherApps: true)
        if let controls {
            keepControlsAccessible()
            controls.restoreAndFocus()
            return controls
        }
        model.preparePanel()
        let window = Self.makeControlsWindow(model: model)
        window.delegate = self
        window.center()
        // Keep window placement saved by earlier releases.
        window.setFrameAutosaveName("Garim.Controls")
        controls = window
        keepControlsAccessible()
        window.makeKeyAndOrderFront(nil)
        return window
    }

    static func makeControlsWindow(model: Model) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: Panel.initialSize),
                              styleMask: .standardAppWindow, backing: .buffered, defer: false)
        configureControlsWindow(window, content: Panel(model: model))
        return window
    }

    static func configureControlsWindow(_ window: NSWindow, content: some View) {
        let host = NSHostingController(rootView: content)
        host.sizingOptions = []
        window.title = AppBrand.name
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.collectionBehavior = [.managed, .fullScreenPrimary]
        window.tabbingMode = .disallowed
        window.contentViewController = host
        window.contentMinSize = Panel.minimumSize
        window.setContentSize(Panel.initialSize)
    }
}
