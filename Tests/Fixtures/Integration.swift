import AppKit
import SwiftUI
import CoreVideo
import HideFromShareCore
import ScreenCaptureKit

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

struct RGB: CustomStringConvertible {
    let r: Int, g: Int, b: Int
    var description: String { "(\(r),\(g),\(b))" }
    var blue: Bool { b > 180 && r < 50 && g < 50 }
    var red: Bool { r > 180 && g < 50 && b < 50 }
    var black: Bool { r < 8 && g < 8 && b < 8 }
    var frosted: Bool { r < 25 && g < 25 && b > 15 && b < 145 }
}

@main @MainActor
struct Integration {
    final class Reader: @unchecked Sendable {
        let size: CGSize
        var frame: FilteredFrame?
        var redCount = 0
        var blueCount = 0
        var count = 0
        init(size: CGSize) { self.size = size }
        func store(_ update: CaptureUpdate) {
            guard case .frame(let next) = update else { return }
            frame = next
            count += 1
            if sample(240, 215).red || sample(420, 215).red { redCount += 1 }
            if sample(140, 215).blue { blueCount += 1 }
        }
        func sample(_ x: CGFloat, _ y: CGFloat) -> RGB {
            guard let buffer = frame?.buffer else { return RGB(r: -1, g: -1, b: -1) }
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            let px = Int(x / size.width * CGFloat(CVPixelBufferGetWidth(buffer)))
            let py = Int(y / size.height * CGFloat(CVPixelBufferGetHeight(buffer)))
            let p = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
                .advanced(by: py * CVPixelBufferGetBytesPerRow(buffer) + px * 4)
            return RGB(r: Int(p[2]), g: Int(p[1]), b: Int(p[0]))
        }
    }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        guard CGPreflightScreenCaptureAccess() else {
            print("Skipped. The test runner has no screen recording permission.")
            exit(77)
        }
        Task {
            do { try await run(); exit(0) }
            catch { print("FAIL", error); exit(1) }
        }
        app.run()
    }

    static func eventually(_ label: String, _ check: () -> Bool) async throws {
        for _ in 0..<150 {
            if check() { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw Failure("timeout " + label)
    }

    static func run() async throws {
        var processes = [Process]()
        var pipes = [Pipe]()
        defer {
            for pipe in pipes { try? pipe.fileHandleForWriting.close() }
            for p in processes where p.isRunning { p.terminate() }
        }
        for name in ["public", "secret"] {
            let p = Process(), pipe = Pipe()
            let url = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name + ".app/Contents/MacOS/ColorApp")
            p.executableURL = url
            p.standardInput = pipe
            try p.run()
            processes.append(p)
            pipes.append(pipe)
        }
        let ids = processes.map(\.processIdentifier)
        let display = DisplayChoice(NSScreen.screens[0])
        let identities = [AppIdentity(ids[0], "app.garim.probe.public"), AppIdentity(ids[1], "app.garim.probe.secret")]
        func policy(_ hide: Bool) -> CapturePolicy {
            CapturePolicy(processes: identities, protected: hide ? ["app.garim.probe.secret"] : [],
                          ownPID: getpid(), ownBundle: "app.garim.mac")
        }
        try await eventually("two fixture windows") {
            let stack = Capture.windowStack(for: policy(true)) ?? []
            return ids.allSatisfy { pid in stack.contains { $0.pid == pid } }
        }
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        guard content.applications.filter({ ids.contains($0.processID) }).count == 2 else {
            throw Failure("fixtures absent from ScreenCaptureKit")
        }
        try await exerciseSeparateFilters(display: display, content: content, apps: identities, red: pipes[1])
        if CommandLine.arguments.contains("--sharing-only") { return }
        let output = OutputWindow()
        defer { output.close() }
        // Start with a positive control: the red fixture really is visible
        // to ScreenCaptureKit without the protected-app policy.
        for (hide, mode) in [(false, Redaction.omit), (true, .black), (true, .omit), (true, .frost)] {
            let reader = Reader(size: display.bounds.size)
            let session = Capture(policy: policy(hide), style: mode, bounds: display.bounds, showCursor: false) { event in
                DispatchQueue.main.async { reader.store(event) }
            }
            defer { session.stop() }
            try await session.start(display: display.id, content: content)
            try await eventually("first frame") { reader.frame != nil }
            let a = reader.sample(140, 215), b = reader.sample(240, 215), c = reader.sample(420, 215)
            print("protected=\(hide) style=\(mode) public=\(a) private=\(b) right=\(c)")
            guard a.blue && c.blue else { throw Failure("public content missing") }
            if !hide {
                guard b.red else { throw Failure("positive control missing") }
            } else if mode == .black {
                guard b.black else { throw Failure("mask absent") }
                try pipes[1].fileHandleForWriting.write(contentsOf: Data([109]))
                try await eventually("moving private window") { reader.sample(240, 215).blue && reader.sample(420, 215).black }
                print("mask tracked private window without a change in public content")
                try pipes[1].fileHandleForWriting.write(contentsOf: Data([114]))
                try await eventually("returning private window") { reader.sample(240, 215).black && reader.sample(420, 215).blue }
                guard output.open(source: display, target: .window), let w = output.window else { throw Failure("output") }
                output.render(reader.frame)
                try await verifyWindow(w, screen: display.bounds.size, black: false)
                for size in [CGSize(width: 420, height: 530), CGSize(width: 740, height: 220)] {
                    w.setContentSize(size)
                    try await verifyWindow(w, screen: display.bounds.size, black: false)
                }
                print("PASS: resized share window preserves the source aspect ratio and mask")
                output.render(nil)
                try await verifyWindow(w, screen: display.bounds.size, black: true)
                output.close()
            } else if mode == .omit {
                guard b.blue else { throw Failure("excluded window did not reveal public app") }
            } else if mode == .frost {
                guard b.frosted else { throw Failure("frost missing") }
            }
            if hide && reader.redCount > 0 { throw Failure("red pixels in protected frames") }
        }
        try await exerciseControls(fixturePIDs: Set(ids), size: display.bounds.size)
        try pipes[1].fileHandleForWriting.write(contentsOf: Data([113]))
        try await eventually("secret fixture quit") { !processes[1].isRunning }
        try await exerciseOfflineSelection(root: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true),
                                           size: display.bounds.size)
        print("PASS: real ScreenCaptureKit stream, moving mask, mode changes, share window and blackout")
    }

    /// Capture only the two synthetic apps. Both feeds stay in memory, so this
    /// exercises simultaneous ScreenCaptureKit filters without a projector.
    static func exerciseSeparateFilters(display: DisplayChoice, content: SCShareableContent,
                                        apps: [AppIdentity], red: Pipe) async throws {
        var rules = SharingRules(selected: Set(apps.map(\.bundle)))
        rules.set(.screenSharing, for: apps[1].bundle)
        rules.set(.hdmi, for: apps[0].bundle)
        let projector = CGDirectDisplayID.max
        let feeds = rules.feeds(for: .both(projector))
        guard feeds.count == 2 else { throw Failure("different scopes need separate filters") }
        for style in Redaction.allCases {
            let meeting = Reader(size: display.bounds.size)
            let hdmi = Reader(size: display.bounds.size)
            var sessions = [Capture]()
            defer { sessions.forEach { $0.stop() } }
            for feed in feeds {
                let policy = CapturePolicy(processes: apps, protected: feed.protected, ownPID: getpid(),
                                           ownBundle: "app.garim.mac")
                guard policy.visible.count == 1 else { throw Failure("expected one public fixture per filter") }
                let reader = feed.destinations == [.window] ? meeting : hdmi
                let session = Capture(policy: policy, style: style, bounds: display.bounds, showCursor: false) { update in
                    DispatchQueue.main.async { reader.store(update) }
                }
                sessions.append(session)
                try await session.start(display: display.id, content: content)
            }
            try await eventually("two independent streams") {
                meeting.sample(140, 215).blue && hdmi.sample(240, 215).red
            }
            switch style {
            case .black:
                guard meeting.sample(240, 215).black && hdmi.sample(140, 215).black else {
                    throw Failure("opposite window masks missing")
                }
                try red.fileHandleForWriting.write(contentsOf: Data([109]))
                try await eventually("split filters follow movement") {
                    meeting.sample(240, 215).blue && meeting.sample(420, 215).black &&
                    hdmi.sample(240, 215).black && hdmi.sample(420, 215).red
                }
                try red.fileHandleForWriting.write(contentsOf: Data([114]))
                try await eventually("split filters follow return") {
                    meeting.sample(240, 215).black && meeting.sample(420, 215).blue &&
                    hdmi.sample(240, 215).red && hdmi.sample(420, 215).black
                }
            case .frost:
                guard meeting.sample(240, 215).frosted else { throw Failure("meeting blur missing") }
            case .omit:
                guard meeting.sample(240, 215).blue else { throw Failure("meeting background missing") }
            }
            guard meeting.redCount == 0 && hdmi.blueCount == 0 else { throw Failure("crossed filter content") }
            print("PASS: separate meeting and HDMI filters, \(style), no excluded colors at sample points")
        }
    }

    static func exerciseControls(fixturePIDs: Set<pid_t>, size: CGSize) async throws {
        let suite = "app.garim.probe." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let provider = { NSWorkspace.shared.runningApplications.filter { fixturePIDs.contains($0.processIdentifier) } }
        let model = Model(defaults: prefs, runningApplications: provider)
        defer { model.stop() }
        guard model.apps.count == 2,
              let secret = model.apps.first(where: { $0.id == "app.garim.probe.secret" })
        else { throw Failure("model must see only the two fixtures") }
        let panel = AppController.makeControlsWindow(model: model)
        panel.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        panel.orderBack(nil)
        defer { panel.orderOut(nil) }
        let view = panel.contentView!
        try await Task.sleep(for: .milliseconds(100))
        func press(_ x: CGFloat, _ top: CGFloat) async throws {
            try await click(panel, x, top)
        }
        try await press(168, view.bounds.height - 35)
        guard model.phase == .idle && !model.hasOutput else { throw Failure("empty-selection guard") }
        let row = model.apps.firstIndex(where: { $0.id == secret.id })!
        try await press(160, CGFloat(148 + 42 * row))
        guard Model(defaults: prefs, runningApplications: provider).selected == [secret.id] else { throw Failure("persistence") }
        try await press(168, view.bounds.height - 35)
        try await eventually("model ready") { model.phase == .ready }
        print("PASS: two clicks from a clean panel to the protected share window")
        guard let w = NSApp.windows.first(where: { $0.title == model.strings.shareWindowTitle && $0.isVisible }) else {
            throw Failure("share window missing")
        }
        print("control flow started, shortcut registered=\(model.hasHotKey)")
        panel.standardWindowButton(.closeButton)?.performClick(nil)
        try await Task.sleep(for: .milliseconds(150))
        guard !panel.isVisible && w.isVisible && model.phase == .ready && model.hasOutput else {
            throw Failure("closing the controls interrupted sharing")
        }
        try await verifyWindow(w, screen: size, black: false)
        print("PASS: closing controls leaves protected output active")
        let originalNumber = w.windowNumber
        w.performMiniaturize(nil)
        try await eventually("minimize share") { w.isMiniaturized }
        model.setStyle(.omit)
        model.setStyle(.black)
        try await eventually("update while minimized") { model.phase == .ready }
        guard w.isMiniaturized && w.windowNumber == originalNumber else {
            throw Failure("changing a filter recreated the minimized window")
        }
        model.showOutput()
        try await eventually("restore shared window") { w.isVisible && !w.isMiniaturized }
        try await verifyWindow(w, screen: size, black: false)
        print("PASS: same protected window after minimize, filter updates and restore")
        model.toggle(secret)
        guard model.phase == .blackout else { throw Failure("last uncheck did not block output") }
        try await verifyWindow(w, screen: size, black: true)
        model.toggle(secret)
        model.start()
        model.setStyle(.frost)
        model.setStyle(.black)
        model.blackout()
        try await Task.sleep(for: .milliseconds(400))
        guard model.phase == .blackout else { throw Failure("superseded capture resumed") }
        try await verifyWindow(w, screen: size, black: true)
        model.start()
        try await eventually("model resume") { model.phase == .ready }
        try await verifyWindow(w, screen: size, black: false)
        w.performClose(nil)
        try await eventually("closing output ends session") { model.phase == .idle && !model.hasOutput && !model.hasHotKey }
        print("PASS: selection, saved preferences, quick changes, emergency stop, resume, window close")
    }

    // Send events exclusively to the test process and the offscreen panel.
    static func click(_ panel: NSWindow, _ x: CGFloat, _ top: CGFloat) async throws {
        guard let view = panel.contentView else { throw Failure("missing panel") }
        let point = NSPoint(x: x, y: view.isFlipped ? top : view.bounds.height - top)
        let location = view.convert(point, to: nil)
        func event(_ kind: NSEvent.EventType) throws -> NSEvent {
            guard let e = NSEvent.mouseEvent(with: kind, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1) else { throw Failure("UI input") }
            return e
        }
        // NSSegmentedControl tracks the mouse synchronously.
        NSApp.postEvent(try event(.leftMouseUp), atStart: true)
        panel.sendEvent(try event(.leftMouseDown))
        try await Task.sleep(for: .milliseconds(120))
    }

    static func exerciseOfflineSelection(root: URL, size: CGSize) async throws {
        let suite = "app.garim.probe." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let secret = "app.garim.probe.secret"
        let model = Model(defaults: prefs, runningApplications: {
            NSWorkspace.shared.runningApplications.filter { app in
                guard let path = app.bundleURL?.deletingLastPathComponent().standardizedFileURL.path else { return false }
                return path == root.standardizedFileURL.path
            }
        }, scanApps: {
            AppCatalog.scan(excluding: "app.garim.mac", roots: [root], useSpotlight: false)
        })
        model.observe()
        defer { model.stop() }
        let panel = AppController.makeControlsWindow(model: model)
        panel.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        panel.orderBack(nil)
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(120))
        guard model.scope == .running, model.visibleApps.map(\.id) == ["app.garim.probe.public"] else {
            throw Failure("running tab must start with the only live fixture")
        }
        try await click(panel, 250, 104)
        try await eventually("all apps") { model.scope == .all && !model.scanning && model.visibleApps.count == 2 }
        guard let editor = panel.firstResponder as? NSTextView else { throw Failure("search field not focused") }
        editor.insertText("secret", replacementRange: NSRange(location: 0, length: 0))
        try await eventually("typed search") { model.visibleApps.map(\.id) == [secret] }
        guard model.visibleApps.first?.running == false else { throw Failure("stopped app marked running") }
        try await Task.sleep(for: .milliseconds(120))
        try await click(panel, 150, 148)
        guard model.selected == [secret] else { throw Failure("offline app not selectable") }
        try await click(panel, 92, 104)
        guard model.scope == .running, model.visibleApps.count == 1, model.search.isEmpty else {
            throw Failure("switching back to running")
        }
        model.start()
        try await eventually("share with preset") { model.phase == .ready }
        guard let window = NSApp.windows.first(where: { $0.title == model.strings.shareWindowTitle && $0.isVisible }) else {
            throw Failure("share missing")
        }
        let process = Process(), pipe = Pipe()
        process.executableURL = root.appendingPathComponent("secret.app/Contents/MacOS/ColorApp")
        process.standardInput = pipe
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        try await eventually("new launch in running tab") { model.visibleApps.contains { $0.id == secret && $0.running } }
        try await eventually("protected relaunch") { model.phase == .ready }
        try await verifyWindow(window, screen: size, black: false)
        model.chooseScope(.all)
        try await eventually("all tab during sharing") { !model.scanning }
        guard model.visibleApps.filter({ $0.id == secret && $0.running }).count == 1 else {
            throw Failure("a running app must appear once")
        }
        try pipe.fileHandleForWriting.write(contentsOf: Data([113]))
        try await eventually("live badge removal") { model.visibleApps.contains { $0.id == secret && !$0.running } }
        guard model.selected == [secret] else { throw Failure("protection lost after quit") }
        print("PASS: tabs, focused search, offline selection, masking on launch, live indicator on quit")
    }

    static func verifyWindow(_ window: NSWindow, screen: CGSize, black: Bool) async throws {
        try await Task.sleep(for: .milliseconds(220))
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        guard let own = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) &&
            $0.owningApplication?.processID == getpid() }) else { throw Failure("output unavailable for sharing") }
        let filter = SCContentFilter(desktopIndependentWindow: own)
        // A window on a 1x display occupies only part of a 2x capture
        // buffer. Request its native size before sampling the rendered video.
        let pixelsPerPoint = CGFloat(filter.pointPixelScale)
        let config = SCStreamConfiguration()
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        config.width = Int((own.frame.width * pixelsPerPoint).rounded())
        config.height = Int((own.frame.height * pixelsPerPoint).rounded())
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        let ci = CIImage(cgImage: image), context = CIContext()
        // The video is centered and aspect-fitted inside the resizable content
        // area. Core Image samples from the bottom left, below the title bar.
        let size = window.contentLayoutRect.size
        let scale = min(size.width / screen.width, size.height / screen.height)
        let origin = CGPoint(x: (size.width - screen.width * scale) / 2,
                             y: (size.height - screen.height * scale) / 2)
        func read(_ x: CGFloat) -> RGB {
            let px = (origin.x + x * scale) * pixelsPerPoint
            let py = (origin.y + (screen.height - 215) * scale) * pixelsPerPoint
            let rect = CGRect(x: floor(px), y: floor(py), width: 1, height: 1)
            var color = [UInt8](repeating: 0, count: 4)
            context.render(ci, toBitmap: &color, rowBytes: 4, bounds: rect, format: .RGBA8,
                           colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            return RGB(r: Int(color[0]), g: Int(color[1]), b: Int(color[2]))
        }
        let publicPixel = read(140), privatePixel = read(240)
        print("share window blackout=\(black) public=\(publicPixel) private=\(privatePixel)")
        guard (black ? publicPixel.black : publicPixel.blue), privatePixel.black else {
            throw Failure("share window content")
        }
    }
}
