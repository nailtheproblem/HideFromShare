import Foundation
import HideFromShareCore

/// A pixel is a unique frame marker. Looking at every render, including
/// transient writes, catches a stale image that was immediately overwritten.
@main @MainActor
enum ModelChecks {
    static var failures = 0
    static var checks = 0
    static func check(_ passed: Bool, _ label: String) {
        checks += 1
        if !passed { failures += 1 }
        print(passed ? "PASS" : "FAIL", label)
    }

    static func flush() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }

    static func waitFor(_ label: String, _ condition: () -> Bool) async {
        let limit = ContinuousClock.now + .seconds(2)
        while !condition() {
            if ContinuousClock.now > limit { fatalError("timeout " + label) }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    static func currentStream() async -> Capture {
        await waitFor("stream startup") { Capture.all.last?.stopped == false }
        return Capture.all.last!
    }

    static func main() async {
        let prefs = UserDefaults()
        let secret = "org.demo.Secret"
        prefs.set([secret], forKey: "protectedBundles")
        prefs.set("frost", forKey: "style")
        prefs.set(true, forKey: "cursor")
        let env = NSWorkspace.shared
        let root = URL(fileURLWithPath: "/Synthetic/Secret.app", isDirectory: true)
        let helperURL = root.appendingPathComponent("Contents/Helpers/Art.app", isDirectory: true)
        let owner = NSRunningApplication(processIdentifier: 900001, bundleIdentifier: secret, bundleURL: root)
        let helper = NSRunningApplication(processIdentifier: 900002, bundleIdentifier: "org.third.art",
            bundleURL: helperURL, executableURL: helperURL.appendingPathComponent("Contents/MacOS/Art"))
        let publicApp = NSRunningApplication(processIdentifier: 900003, bundleIdentifier: "org.demo.secretary",
            bundleURL: URL(fileURLWithPath: "/Synthetic/Secret.app-copy.app", isDirectory: true),
            executableURL: URL(fileURLWithPath: "/Synthetic/Secret.app-copy.app/Contents/MacOS/Office"))
        // Simulate startup with only a surviving helper. No catalog, parent
        // process or registered host URL is available to identify its owner.
        env.runningApplications = [helper, publicApp]
        prefs.set("unknown", forKey: "interfaceLanguage")
        let cold = Model(defaults: prefs, scanApps: { [] })
        check(cold.language == .system, "invalid language falls back to system")
        cold.setLanguage(.korean)
        cold.start()
        let unresolved = await currentStream()
        check(!unresolved.policy.admits(900002, bundle: "org.third.art")
              && unresolved.policy.admits(900003, bundle: "org.demo.secretary"),
              "unknown embedded helper excluded on cold start")
        cold.stop()
        let existing = UserDefaults()
        existing.set([secret], forKey: "protectedBundles")
        let editing = Model(defaults: existing, scanApps: { [] })
        let otherRule = AppChoice(id: "org.unrelated", name: "Unrelated")
        editing.toggle(otherRule)
        editing.toggle(otherRule)
        check(existing.stringArray(forKey: "protectedBundles") == [secret],
              "editing a different rule preserves the original stored spelling")

        env.locations[secret] = root
        env.locations[secret.lowercased()] = root
        var noExecutable = helper
        noExecutable.executableURL = nil
        env.runningApplications = [noExecutable, publicApp]
        let registered = Model(defaults: prefs, scanApps: { [] })
        check(registered.language == .korean && registered.strings[.all] == "전체", "language persists across launches")
        registered.start()
        let registeredStream = await currentStream()
        check(registeredStream.policy.hidden.contains(900002), "registered parent and nested bundle without executable")
        registered.stop()
        env.locations = [:]

        // The process list can become more precise while the OS supplies
        // its asynchronous app snapshot, before a notification is delivered.
        var unresolvedProcess = helper
        unresolvedProcess.bundleURL = nil
        unresolvedProcess.executableURL = nil
        env.runningApplications = [owner, unresolvedProcess, publicApp]
        let starting = Model(defaults: prefs, scanApps: { [] })
        SCShareableContent.hold = true
        starting.start()
        await waitFor("metadata in flight") { SCShareableContent.pending != nil }
        env.runningApplications = [owner, helper, publicApp]
        SCShareableContent.hold = false
        SCShareableContent.pending?.resume()
        SCShareableContent.pending = nil
        let joined = await currentStream()
        check(!joined.policy.admits(900002, bundle: "org.third.art")
              && joined.policy.admits(900003, bundle: "org.demo.secretary"),
              "helper discovered while preparing is excluded from the first filter")
        starting.stop()

        env.runningApplications = [owner, unresolvedProcess, publicApp]
        let late = Model(defaults: prefs, scanApps: { [] })
        late.start()
        let provisional = await currentStream()
        env.runningApplications = [owner, helper, publicApp]
        provisional.update(.frame(21))
        await flush()
        check(!VideoSurface.painted.contains(21) && VideoSurface.pixel == nil,
              "new helper metadata before first paint invalidates a provisional frame")
        late.stop()

        env.runningApplications = [owner, helper, publicApp]
        let model = Model(defaults: prefs, scanApps: { [] })
        model.observe()
        check(model.style == .frost && model.showCursor && prefs.stringArray(forKey: "protectedBundles") == [secret],
              "load preserves stored preferences")
        model.start()
        let first = await currentStream()
        check(first.policy.hidden == [900001, 900002] && first.policy.admits(900003, bundle: "org.demo.secretary"),
              "running parent, unrelated helper ID, similarly named neighbor")
        first.update(.frame(1))
        await flush()
        check(model.phase == .ready && VideoSurface.pixel == 1, "current marker displayed")
        env.runningApplications = [helper, publicApp]
        env.notify(NSWorkspace.didTerminateApplicationNotification)
        await waitFor("parent removed") { !model.visibleApps.contains { $0.id.lowercased() == secret.lowercased() } }
        let orphaned = await currentStream()
        check(!orphaned.policy.admits(900002, bundle: "org.third.art"), "surviving nested helper stays private after parent exit")
        let replacement = NSRunningApplication(processIdentifier: 900006, bundleIdentifier: "org.unrelated",
            bundleURL: root, executableURL: root.appendingPathComponent("Contents/MacOS/NewApp"))
        env.runningApplications = [replacement, publicApp]
        env.notify(NSWorkspace.didLaunchApplicationNotification)
        await waitFor("directory reuse") { model.visibleApps.contains { $0.id == "org.unrelated" } }
        let reused = await currentStream()
        check(reused.policy.admits(900006, bundle: "org.unrelated"), "unrelated standalone app reusing a former path")
        let relaunched = NSRunningApplication(processIdentifier: 900004, bundleIdentifier: "ORG.DEMO.SECRET", bundleURL: root)
        env.runningApplications = [relaunched, helper, publicApp]
        env.notify(NSWorkspace.didLaunchApplicationNotification)
        await waitFor("relaunch") { model.visibleApps.contains { $0.id.lowercased() == secret.lowercased() } }
        let relaunchedStream = await currentStream()
        check(relaunchedStream.policy.hidden == [900004, 900002] && relaunchedStream.policy.admits(900003, bundle: "org.demo.secretary"),
              "relaunch with changed PID and case")
        check(model.apps.filter { $0.id.lowercased() == secret.lowercased() }.count == 1
            && model.visibleApps.contains { model.selected.contains($0.id) }, "saved selection, one checked row")
        relaunchedStream.update(.frame(2))
        await flush()
        // A PID that had been allowed now belongs to the protected identity.
        let swapped = NSRunningApplication(processIdentifier: 900003, bundleIdentifier: secret, bundleURL: root)
        let editor = NSRunningApplication(processIdentifier: 900005, bundleIdentifier: "org.editor", bundleURL: nil)
        env.runningApplications = [swapped, editor]
        let count = VideoSurface.painted.count
        env.notify(NSWorkspace.didTerminateApplicationNotification)
        relaunchedStream.update(.frame(3))
        await flush()
        check(VideoSurface.pixel == nil && VideoSurface.painted.count == count,
              "revocation invalidates old output before the catalog debounce")
        await waitFor("replacement") { model.visibleApps.contains { $0.id == "org.editor" } }
        let revision = await currentStream()
        check(revision.policy.hidden.contains(900003) && revision.policy.admits(900005, bundle: "org.editor"),
              "reused PID reclassified, unrelated editor allowed")
        revision.update(.frame(4))
        await flush()
        env.runningApplications.append(NSRunningApplication(processIdentifier: 900020, bundleIdentifier: "org.agent",
                                                           bundleURL: nil, activationPolicy: .accessory))
        env.notify(NSWorkspace.didLaunchApplicationNotification)
        await flush()
        check(!revision.stopped && VideoSurface.pixel == 4, "unrelated background launch does not blank output")
        let window = NSWindow.front!
        check(window.styleMask == [.titled, .closable, .miniaturizable, .resizable]
              && window.collectionBehavior.contains(.fullScreenPrimary), "standard window controls requested")
        window.isMiniaturized = true
        let streamsBeforeLanguageChange = Capture.all.count
        for language in AppLanguage.supported {
            model.setLanguage(language)
            let strings = AppStrings(language)
            check(window.title == strings.shareWindowTitle && window.contentView?.accessibilityLabel == strings[.sharedView]
                  && model.strings.language == language && prefs.string(forKey: "interfaceLanguage") == language.rawValue,
                  "window and accessibility language " + language.rawValue)
        }
        check(NSWindow.front === window && window.isMiniaturized && Capture.all.count == streamsBeforeLanguageChange
              && !revision.stopped && VideoSurface.pixel == 4 && model.phase == .ready
              && model.style == .frost && model.showCursor && prefs.stringArray(forKey: "protectedBundles") == [secret],
              "language change preserves window, stream, selection and settings")
        model.setStyle(.omit)
        let intermediate = await currentStream()
        model.setStyle(.black)
        let final = await currentStream()
        let base = VideoSurface.painted.count
        for stream in [first, orphaned, relaunchedStream, revision, intermediate] {
            stream.update(.frame(5)); stream.update(.blank); stream.update(.interrupted)
        }
        await flush()
        check(VideoSurface.painted.count == base && VideoSurface.pixel == nil && model.phase == .preparing,
              "rapid filters reject superseded frames, blanks and stops")
        check(window === NSWindow.front && window.isMiniaturized && !window.isClosed,
              "filter updates keep the minimized window")
        model.showOutput()
        check(window === NSWindow.front && !window.isMiniaturized && VideoSurface.pixel == nil,
              "restore keeps window identity and leaves the surface clear")
        final.update(.frame(6))
        await flush()
        check(VideoSurface.pixel == 6 && model.phase == .ready, "latest filter renders normally")
        final.update(.frame(7))
        model.blackout()
        model.setLanguage(.system)
        check(model.phase == .blackout && VideoSurface.pixel == nil && model.strings.language == AppLanguage.system.resolved(),
              "switching to the system language never resumes a blacked out view")
        model.setStyle(.frost)
        env.notify(NSWorkspace.didLaunchApplicationNotification)
        await flush()
        check(VideoSurface.pixel == nil && model.phase == .blackout && !VideoSurface.painted.contains(7),
              "queued frame and style change cannot leave blackout")
        model.start()
        let resumed = await currentStream()
        final.update(.frame(8))
        resumed.update(.frame(9))
        final.update(.interrupted)
        await flush()
        check(VideoSurface.pixel == 9 && !VideoSurface.painted.contains(8) && model.phase == .ready,
              "resume uses only the new stream")
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            let old = await currentStream()
            env.notify(name)
            old.update(.frame(10))
            await flush()
            check(model.phase == .blackout && VideoSurface.pixel == nil && !VideoSurface.painted.contains(10),
                  "late frame after " + name.rawValue)
            model.start()
            let awake = await currentStream()
            awake.update(.frame(11))
            await flush()
        }
        let closing = await currentStream()
        closing.update(.frame(17))
        window.close()
        closing.update(.frame(18))
        await flush()
        check(model.phase == .idle && !model.hasOutput && !model.hasHotKey && closing.stopped
              && VideoSurface.pixel == nil && !VideoSurface.painted.contains(where: { $0 == 17 || $0 == 18 }),
              "close stops the stream without a recursive close or late paint")
        model.start()
        let prior = await currentStream()
        prior.update(.frame(19))
        await flush()
        let selected = AppChoice(id: secret, name: "Secret", url: root)
        model.toggle(selected)
        prior.update(.frame(20))
        await flush()
        check(model.selected.isEmpty && model.phase == .blackout && VideoSurface.pixel == nil
              && !VideoSurface.painted.contains(20), "last deselection blocks output immediately")
        model.toggle(selected)
        check(model.phase == .blackout && VideoSurface.pixel == nil, "selecting again requires an explicit resume")
        model.stop()
        model.start()
        let revoked = await currentStream()
        revoked.update(.frame(22))
        await flush()
        env.runningApplications = [owner, publicApp]
        env.notify(NSWorkspace.didTerminateApplicationNotification)
        model.blackout()
        await waitFor("catalog refresh in blackout") {
            model.visibleApps.contains { $0.id == "org.demo.secretary" }
        }
        revoked.update(.frame(23))
        await flush()
        check(model.phase == .blackout && VideoSurface.pixel == nil && !VideoSurface.painted.contains(23)
              && revoked.stopped, "blackout overrides a pending replacement")
        model.stop()
        SCShareableContent.hold = true
        model.start()
        await waitFor("pending start") { SCShareableContent.pending != nil }
        let streams = Capture.all.count
        env.notify(NSWorkspace.willSleepNotification)
        SCShareableContent.hold = false
        SCShareableContent.pending?.resume()
        SCShareableContent.pending = nil
        await flush()
        check(model.phase == .blackout && Capture.all.count == streams && VideoSurface.pixel == nil,
              "deferred startup cannot override sleep")
        model.stop()
        model.chooseTarget(.external(2))
        model.start()
        let external = await currentStream()
        check(NSWindow.front?.styleMask == [.borderless] && NSWindow.front?.canHide == false,
              "independent external screen stays borderless")
        external.update(.frame(12))
        await flush()
        NSScreen.screens = [2, 1]
        NSScreen.notify()
        external.update(.frame(13))
        await flush()
        check(model.phase == .blackout && NSWindow.refits == 1 && VideoSurface.pixel == nil
              && !VideoSurface.painted.contains(13), "rearrangement leaves an independent target black")
        model.start()
        let unplugged = await currentStream()
        unplugged.update(.frame(14))
        NSScreen.screens = [1]
        NSScreen.notify()
        unplugged.update(.frame(15))
        await flush()
        check(model.phase == .idle && !model.hasOutput && model.destination == .window && VideoSurface.pixel == nil
              && !VideoSurface.painted.contains(where: { $0 == 14 || $0 == 15 }),
              "disconnect rejects both queued and late frames")
        NSScreen.screens = [1, 2]
        NSScreen.notify()
        model.chooseTarget(.external(2))
        model.start()
        let mirrored = await currentStream()
        NSScreen.mirrored = true
        NSScreen.notify()
        mirrored.update(.frame(16))
        await flush()
        check(model.phase == .idle && !model.hasOutput && !VideoSurface.painted.contains(16),
              "mirroring stops output and rejects the old frame")
        model.stop()
        await checkSharingOutputs()
        await checkReleaseTransitions()
        print("RESULT", checks, "checks,", failures, "failures. Rendered markers", VideoSurface.painted)
        if failures > 0 { exit(1) }
    }
}
