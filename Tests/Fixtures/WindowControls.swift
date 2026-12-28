import AppKit
import HideFromShareCore

/// Drives only this test application's windows, with no screen capture or
/// keyboard events posted to other applications.
@main @MainActor
struct WindowControls {
    private static func check(_ condition: Bool, _ message: String) {
        if !condition { print("FAIL: " + message); exit(1) }
    }

    private static func settle(_ seconds: Double = 0.12) {
        let until = Date().addingTimeInterval(seconds)
        while Date() < until {
            if let event = NSApp.nextEvent(matching: .any, until: until, inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
            NSApp.updateWindows()
        }
    }

    private static func expect(_ label: String, _ test: () -> Bool) {
        let deadline = Date().addingTimeInterval(4)
        while !test() && Date() < deadline { settle(0.03) }
        check(test(), label)
    }

    private static func send(_ text: String, _ code: UInt16, to window: NSWindow,
                             flags: NSEvent.ModifierFlags = .command) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, characters: text, charactersIgnoringModifiers: text,
            isARepeat: false, keyCode: code)!
        NSApp.sendEvent(event)
        settle()
    }

    private static func checkButtons(_ window: NSWindow) {
        check(window.styleMask.contains(.standardAppWindow), "standard window style")
        check(window.collectionBehavior.contains(.fullScreenPrimary), "fullscreen behavior")
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = window.standardWindowButton(type) else { print("missing button", type.rawValue); exit(1) }
            check(!button.isHiddenOrHasHiddenAncestor && button.isEnabled, "hidden or disabled button \(type.rawValue)")
        }
        let before = window.frame
        window.setContentSize(NSSize(width: 705, height: 510))
        settle()
        check(abs((window.contentView?.bounds.width ?? 0) - 705) < 2, "resize width")
        check(abs((window.contentView?.bounds.height ?? 0) - 510) < 2, "resize height")
        let normal = window.frame
        window.performZoom(nil)
        expect("zoom") { window.frame.width > normal.width || window.frame.height > normal.height }
        settle(0.3)
        window.performZoom(nil)
        expect("unzoom") { abs(window.frame.width - normal.width) < 2 }
        settle(0.3)
        window.setFrame(before, display: true)
        print("PASS: traffic lights, resize, zoom and restore — \(window.title)")
    }

    private static func exerciseFullScreen(_ window: NSWindow) {
        var entered = false, exited = false
        let center = NotificationCenter.default
        let start = center.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated { entered = true }
        }
        let finish = center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated { exited = true }
        }
        defer { center.removeObserver(start); center.removeObserver(finish) }
        send("f", 3, to: window, flags: [.command, .control])
        expect("enter full screen") { entered && window.styleMask.contains(.fullScreen) }
        send("f", 3, to: window, flags: [.command, .control])
        expect("exit full screen") { exited && !window.styleMask.contains(.fullScreen) }
        expect("window controls ready after full screen") {
            window.isKeyWindow && window.standardWindowButton(.miniaturizeButton)?.isEnabled == true
        }
        settle(0.4)
        print("PASS: Ctrl-Cmd-F enters and exits full screen")
    }

    static func main() {
        let projector = NSRect(x: -1280, y: 0, width: 1280, height: 720)
        let source = NSRect(x: 0, y: 52, width: 1040, height: 700)
        let overlaid = NSRect(x: -1050, y: 180, width: 420, height: 460)
        let moved = AppController.relocatedControls(overlaid, coveredBy: projector, available: source)
        check(moved == NSRect(x: 310, y: 172, width: 420, height: 460), "move covered controls to the source")
        check(AppController.relocatedControls(source, coveredBy: projector, available: source) == nil,
              "preserve an accessible saved position")
        check(AppController.relocatedControls(projector, coveredBy: projector, available: source) == source,
              "fit a large settings window inside the smaller source screen")
        print("PASS: controls stay accessible when the output covers their saved position")
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.finishLaunching()
        let suite = "app.garim.window-check." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = Model(defaults: defaults, runningApplications: { [] }, scanApps: { [] })
        let controller = AppController(model: model)
        app.delegate = controller
        controller.installMenu()
        let menu = controller.contextMenu()
        guard let index = menu.items.firstIndex(where: { $0.title == model.strings.format(.quitApp, AppBrand.name) }) else { exit(1) }
        check(menu.items[index].target === app && menu.items[index].action == #selector(NSApplication.terminate(_:)),
              "status menu quit command")
        if !CommandLine.arguments.contains("--context") {
            let first = controller.presentControls()
            settle(0.25)
            expect("controls focused") { app.keyWindow === first }
            checkButtons(first)
            if CommandLine.arguments.contains("--full-screen") { exerciseFullScreen(first) }
            model.chooseScope(.all)
            model.search = "test"
            for language in AppLanguage.supported {
                model.setLanguage(language)
                settle()
                let strings = AppStrings(language)
                check(app.mainMenu?.items.contains { $0.submenu?.title == strings[.file] } == true, "file menu language")
                check(controller.contextMenu().items.last?.title == strings.format(.quitApp, AppBrand.name),
                      "quit item language")
                check(model.scope == .all, "language switch changed the app list (\(language.rawValue))")
                check(model.search == "test", "language switch changed the search text (\(language.rawValue))")
                check(first.isVisible && !first.isMiniaturized, "language switch hid the controls")
                if app.isActive {
                    check(app.keyWindow === first, "language switch changed the active window")
                } else {
                    // macOS clears the key window when another app becomes active.
                    check(app.keyWindow == nil && !first.isKeyWindow, "unexpected background key window")
                }
            }
            model.setLanguage(.system)
            if !app.isActive {
                check(controller.presentControls() === first, "reactivation replaced the search window")
            }
            expect("search window focused after language changes") { app.isActive && app.keyWindow === first }
            check(model.scope == .all && model.search == "test", "search lost on reactivation")
            print("PASS: language switching preserves search and updates menus")
            send("m", 46, to: first)
            expect("Cmd-M") { first.isMiniaturized }
            settle(0.4)
            let restored = controller.presentControls()
            check(restored === first && model.search == "test", "controls were recreated or search was lost")
            expect("restore controls") { !first.isMiniaturized && first.isVisible }
            settle(0.4)
            first.standardWindowButton(.closeButton)?.performClick(nil)
            expect("native close") { !first.isVisible }
            let second = controller.presentControls()
            check(first !== second, "closed window was reused")
            expect("reopened controls focused") { app.keyWindow === second }
            send("w", 13, to: second)
            expect("Cmd-W") { !second.isVisible }
            print("PASS: Cmd-M, restoring search, native close, reopening, Cmd-W")
            let output = OutputWindow()
            let source = DisplayChoice(NSScreen.screens[0])
            check(output.open(source: source, target: .window), "open share window")
            guard let window = output.window else { exit(1) }
            settle()
            checkButtons(window)
            if CommandLine.arguments.contains("--full-screen") { exerciseFullScreen(window) }
            window.standardWindowButton(.miniaturizeButton)?.performClick(nil)
            expect("yellow button") { window.isMiniaturized }
            settle(0.4)
            check(output.open(source: source, target: .window) && output.window === window && window.isMiniaturized,
                  "a filter change replaced or restored the minimized window")
            output.bringForward()
            expect("restore output") { !window.isMiniaturized && window.isVisible }
            settle(0.4)
            output.close()
            print("PASS: yellow button, window identity and share restoration")
        }
        let token = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                                           object: app, queue: .main) { _ in
            print("PASS: termination requested")
            fflush(stdout)
        }
        withExtendedLifetime((controller, token)) {
            if CommandLine.arguments.contains("--context") {
                menu.performActionForItem(at: index)
            } else {
                let last = controller.presentControls()
                settle()
                send("q", 12, to: last)
            }
            print("FAIL: app stayed alive")
            exit(1)
        }
    }
}
