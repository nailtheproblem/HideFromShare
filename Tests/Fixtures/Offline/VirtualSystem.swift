// Compile only with the offline copy of Model.swift, with Foundation and
// Combine in place of the three platform imports. No AppKit / screen APIs.
import Foundation
import HideFromShareCore

typealias CGDirectDisplayID = UInt32

final class UserDefaults {
    static let standard = UserDefaults()
    var values: [String: Any] = [:]
    func dictionary(forKey key: String) -> [String: Any]? { values[key] as? [String: Any] }
    func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
    func string(forKey key: String) -> String? { values[key] as? String }
    func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    func set(_ value: Any, forKey key: String) { values[key] = value }
}

struct NSRunningApplication {
    enum Policy { case regular, accessory }
    let processIdentifier: pid_t
    let bundleIdentifier: String?
    var bundleURL: URL?
    var executableURL: URL?
    var localizedName: String? { bundleIdentifier }
    var activationPolicy: Policy = .regular
    var isTerminated = false
}

final class NSWorkspace {
    static let shared = NSWorkspace()
    static let didLaunchApplicationNotification = Notification.Name("test.launch")
    static let didTerminateApplicationNotification = Notification.Name("test.quit")
    static let willSleepNotification = Notification.Name("test.sleep")
    static let screensDidSleepNotification = Notification.Name("test.screenSleep")
    static let sessionDidResignActiveNotification = Notification.Name("test.lock")
    var runningApplications = [NSRunningApplication]()
    var locations = [String: URL]()
    let notificationCenter = NotificationCenter()
    func urlForApplication(withBundleIdentifier id: String) -> URL? { locations[id] }
    func open(_ url: URL) { fatalError("unexpected settings call") }
    func notify(_ name: Notification.Name) { notificationCenter.post(name: name, object: nil) }
}

enum AppCatalog {
    static var applicationFolders: [URL] { [] }
    static func scan(excluding: String) -> [AppChoice] { fatalError("unexpected catalog scan") }
    static func readApp(at url: URL) -> AppChoice? { fatalError("unexpected app lookup") }
}

enum NSApplication {
    static let didChangeScreenParametersNotification = Notification.Name("test.displays")
}
enum NSApp {
    static func terminate(_ sender: Any?) { fatalError("unexpected quit") }
}
final class NSOpenPanel {
    enum Kind { case applicationBundle }
    enum Result { case OK }
    var allowedContentTypes: [Kind] = []
    var allowsMultipleSelection = false, canChooseDirectories = false
    var directoryURL: URL?
    var prompt = ""
    var urls = [URL]()
    func runModal() -> Result { fatalError("unexpected picker") }
}
struct NSScreen: ExpressibleByIntegerLiteral {
    let displayID: UInt32
    var frame: CGRect { CGRect(x: Int(displayID - 1) * 1280, y: 0, width: 1280, height: 720) }
    var visibleFrame: CGRect { frame }
    init(integerLiteral value: UInt32) { displayID = value }
    static var screens: [NSScreen] = [1, 2]
    static var mirrored = false
    static func notify() {
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }
}
struct DisplayChoice: Equatable {
    let id: UInt32
    let name = "virtual"
    let bounds = CGRect(x: 0, y: 0, width: 160, height: 90)
    init(_ screen: NSScreen) { id = screen.displayID }
}
func CGDisplayIsBuiltin(_ id: UInt32) -> Int { id == 1 ? 1 : 0 }
func CGDisplayIsInMirrorSet(_ id: UInt32) -> Int { NSScreen.mirrored ? 1 : 0 }
@MainActor enum ScreenPermission {
    static var allowed = true
    static var request: (() -> Bool)?
}
@MainActor func CGPreflightScreenCaptureAccess() -> Bool { ScreenPermission.allowed }
@MainActor func CGRequestScreenCaptureAccess() -> Bool {
    guard let request = ScreenPermission.request else { fatalError("unexpected permission request") }
    return request()
}

final class BlackoutKey {
    var action: (() -> Void)?
    func register() -> Bool { true }
    func unregister() {}
}

typealias FilteredFrame = UInt8
final class VideoSurface {
    static var pixel: UInt8?
    static var painted = [UInt8]()
    private(set) var current: UInt8?
    private(set) var history = [UInt8]()
    private(set) var accessibilityLabel: String?
    func setAccessibilityLabel(_ label: String) { accessibilityLabel = label }
    init(frame: CGRect) {}
    func paint(_ pixel: UInt8?) {
        Self.pixel = pixel
        current = pixel
        if let pixel { Self.painted.append(pixel); history.append(pixel) }
    }
}

@MainActor protocol NSWindowDelegate: AnyObject {
    func windowWillClose(_ notification: Notification)
}

/// A value-only test surface for the real OutputWindow and restoreAndFocus.
@MainActor final class NSWindow {
    enum Style { case titled, closable, miniaturizable, resizable, borderless }
    typealias StyleMask = Set<Style>
    enum Behavior { case managed, fullScreenPrimary, canJoinAllSpaces, fullScreenAuxiliary, stationary, ignoresCycle }
    enum Property { case none, disallowed, screenSaver, black, buffered }
    static weak var front: NSWindow?
    static weak var share: NSWindow?
    static weak var external: NSWindow?
    static var refits = 0
    weak var delegate: NSWindowDelegate?
    let styleMask: StyleMask
    var contentLayoutRect: CGRect
    var contentView: VideoSurface?
    var title = ""
    var collectionBehavior = Set<Behavior>()
    var contentMinSize = CGSize.zero
    var canHide = true, hasShadow = true, isMovable = true, isRestorable = true
    var hidesOnDeactivate = true, isOpaque = false, isReleasedWhenClosed = true
    var isMiniaturized = false, isClosed = false
    var level = Property.none, backgroundColor = Property.none, tabbingMode = Property.none
    var titlebarSeparatorStyle = Property.none, animationBehavior = Property.none
    init(contentRect: CGRect, styleMask: StyleMask, backing: Property, defer: Bool) {
        self.contentLayoutRect = contentRect
        self.styleMask = styleMask
    }
    func setFrame(_ frame: CGRect, display: Bool) {
        contentLayoutRect = frame
        if display { Self.refits += 1 }
    }
    func makeKeyAndOrderFront(_ sender: Any?) { Self.front = self; Self.share = self }
    func orderFrontRegardless() { Self.front = self; Self.external = self }
    func deminiaturize(_ sender: Any?) { isMiniaturized = false }
    func close() {
        precondition(!isClosed, "recursive close")
        isClosed = true
        delegate?.windowWillClose(Notification(name: .init("test.closed"), object: self))
        if Self.front === self { Self.front = nil }
        if Self.share === self { Self.share = nil }
        if Self.external === self { Self.external = nil }
    }
}

struct SCShareableContent {
    @MainActor static var hold = false
    @MainActor static var pending: CheckedContinuation<Void, Never>?
    @MainActor static func excludingDesktopWindows(_ excluded: Bool, onScreenWindowsOnly: Bool) async throws -> Self {
        if hold { await withCheckedContinuation { pending = $0 } }
        return Self()
    }
}
enum CaptureProblem: Error { case missingDisplay, noPublicApps }
enum CaptureUpdate: Sendable { case frame(UInt8), blank, interrupted }
final class Capture {
    static var all = [Capture]()
    static var failOnStart: Int?
    let policy: CapturePolicy
    let update: @Sendable (CaptureUpdate) -> Void
    var stopped = false
    init(policy: CapturePolicy, style: Redaction, bounds: CGRect, showCursor: Bool,
         update: @escaping @Sendable (CaptureUpdate) -> Void) {
        self.policy = policy
        self.update = update
    }
    func start(display: UInt32, content: SCShareableContent) async throws {
        Self.all.append(self)
        if Self.failOnStart == Self.all.count { throw CaptureProblem.noPublicApps }
    }
    // Keep the callback to simulate late delivery even after cancellation.
    func stop() { stopped = true }
}
