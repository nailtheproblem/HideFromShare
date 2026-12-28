import Foundation
import HideFromShareCore

extension ModelChecks {
    /// Distinct frame markers let us detect a frame reaching the wrong
    /// audience even if a later frame immediately overwrites it.
    static func checkSharingOutputs() async {
        NSScreen.mirrored = false
        NSScreen.screens = [1, 2]
        let env = NSWorkspace.shared
        let chat = AppChoice(id: "org.demo.Chat", name: "Chat")
        let mail = AppChoice(id: "org.demo.Mail", name: "Mail")
        let slides = AppChoice(id: "org.demo.Slides", name: "Slides")
        env.runningApplications = [
            NSRunningApplication(processIdentifier: 101, bundleIdentifier: chat.id),
            NSRunningApplication(processIdentifier: 102, bundleIdentifier: mail.id),
            NSRunningApplication(processIdentifier: 103, bundleIdentifier: slides.id),
            NSRunningApplication(processIdentifier: 104, bundleIdentifier: chat.id + ".helper")
        ]
        let defaults = UserDefaults()
        defaults.set(["org.demo.Chat", "org.demo.Mail"], forKey: "protectedBundles")
        let model = Model(defaults: defaults, scanApps: { [] })
        model.observe()
        check(model.sharing.commonScope == .both && model.destination == .window,
              "legacy selections default to both without starting HDMI")
        model.setSharing(.hdmi)
        check(model.destination == .external(2) && !model.hasOutput, "HDMI only preselects the sole extended display")
        model.chooseTarget(.window)
        check(model.destination == .external(2), "cannot route HDMI-only rules to an unfiltered share window")
        let restored = Model(defaults: defaults, scanApps: { [] })
        restored.toggle(slides)
        check(restored.sharing.scope(for: slides.id) == .hdmi && restored.sharing.commonScope == .hdmi,
              "global sharing preference is used by new apps after relaunch")
        model.setSharing(.screenSharing)
        check(model.destination == .window && !model.hasOutput, "screen sharing only returns to the share window")
        model.setSharing(.hdmi, for: mail)
        let saved = Model(defaults: defaults, scanApps: { [] })
        check(saved.sharing == model.sharing && saved.sharing.commonScope == nil,
              "different app scopes survive relaunch")
        model.chooseTarget(.both(2))
        let before = Capture.all.count
        model.start()
        await waitFor("two independent filters") { Capture.all.count == before + 2 }
        let screen = Capture.all[before], hdmi = Capture.all[before + 1]
        guard let share = NSWindow.share, let external = NSWindow.external,
              let sharedView = share.contentView, let externalView = external.contentView
        else { fatalError("Expected both windows") }
        check(model.activeExternalID == 2 && share.title == model.strings.shareWindowTitle && share.title != external.title,
              "the two surfaces have distinct window titles")
        check(screen.policy.hidden == [101, 104] && screen.policy.admits(102, bundle: mail.id)
              && screen.policy.admits(103, bundle: slides.id), "share window excludes chat and its helper only")
        check(hdmi.policy.hidden == [102] && hdmi.policy.admits(101, bundle: chat.id)
              && hdmi.policy.admits(103, bundle: slides.id), "HDMI excludes mail and admits chat")
        screen.update(.frame(31))
        await flush()
        check(model.phase == .preparing && sharedView.history.isEmpty && externalView.history.isEmpty,
              "neither output paints before both filters are ready")
        hdmi.update(.frame(41))
        await flush()
        check(model.phase == .ready && sharedView.current == 31 && externalView.current == 41,
              "initial frames are routed to their own windows")
        hdmi.update(.frame(42))
        screen.update(.frame(32))
        await flush()
        check(sharedView.history == [31, 32] && externalView.history == [41, 42],
              "reordered frame delivery cannot cross outputs")
        model.setLanguage(.korean)
        check(share.title == "HideFromShare 공유창" && external.title != share.title && !hdmi.stopped && !screen.stopped,
              "language changes retain both independent streams")
        share.isMiniaturized = true
        screen.update(.frame(33))
        model.setSharing(.both, for: chat)
        hdmi.update(.frame(43))
        await flush()
        check(model.phase == .blackout && screen.stopped && hdmi.stopped && sharedView.current == nil
              && externalView.current == nil && !sharedView.history.contains(33) && !externalView.history.contains(43),
              "editing a rule blacks both outputs and discards queued and late frames")
        model.setSharing(.both)
        check(model.phase == .blackout && Capture.all.count == before + 2,
              "a bulk edit while blacked out cannot resume either output")
        model.start()
        let common = await currentStream()
        common.update(.frame(51))
        await flush()
        check(Capture.all.count == before + 3 && common.policy.hidden == [101, 102, 104]
              && sharedView.current == 51 && externalView.current == 51
              && NSWindow.share === share && share.isMiniaturized && NSWindow.external === external,
              "identical rules use one stream and preserve the minimized meeting window")
        model.setSharing(.screenSharing, for: chat)
        model.setSharing(.hdmi, for: mail)
        model.start()
        await waitFor("split restored") { Capture.all.count == before + 5 }
        let split = Array(Capture.all.suffix(2))
        split[0].update(.frame(34))
        split[1].update(.frame(44))
        await flush()
        share.close()
        split[0].update(.frame(35))
        split[1].update(.frame(45))
        await flush()
        check(model.phase == .blackout && model.hasOutput && !model.hasShareWindow && !external.isClosed
              && externalView.current == nil && sharedView.current == nil && split.allSatisfy(\.stopped)
              && !externalView.history.contains(45), "closing the share window leaves HDMI covered")
        model.start()
        await waitFor("dual resume") { Capture.all.count == before + 7 }
        let recovered = Array(Capture.all.suffix(2))
        recovered[0].update(.frame(36))
        recovered[1].update(.frame(46))
        await flush()
        check(NSWindow.share !== share && NSWindow.external === external && externalView.current == 46
              && NSWindow.share?.contentView?.current == 36, "resume recreates only the closed share window")
        recovered[1].update(.interrupted)
        recovered[0].update(.frame(37))
        await flush()
        check(model.phase == .error(.interrupted) && recovered.allSatisfy(\.stopped)
              && externalView.current == nil && NSWindow.share?.contentView?.current == nil,
              "one stream interruption clears both surfaces")
        Capture.failOnStart = Capture.all.count + 2
        model.start()
        await waitFor("second filter fails") { model.phase == .error(.noPublicApps) }
        Capture.failOnStart = nil
        check(Capture.all.suffix(2).allSatisfy(\.stopped) && externalView.current == nil
              && NSWindow.share?.contentView?.current == nil, "no unfiltered fallback when one output lacks a public app")
        model.stop()
        check(model.activeExternalID == nil && NSWindow.share == nil && NSWindow.external == nil && !model.hasOutput && !model.hasHotKey,
              "stop closes both surfaces and releases the shortcut")
        await checkSharingDisplayChanges(model: model)
        await checkSharingPolicyChanges(model: model, mail: mail)
    }

    private static func checkSharingDisplayChanges(model: Model) async {
        let count = Capture.all.count
        model.start()
        await waitFor("dual output before unplug") { Capture.all.count == count + 2 }
        let active = Array(Capture.all.suffix(2))
        active[0].update(.frame(61))
        active[1].update(.frame(62))
        await flush()
        active[1].update(.frame(63))
        NSScreen.screens = [1]
        NSScreen.notify()
        active[0].update(.frame(64))
        await flush()
        check(active.allSatisfy(\.stopped) && !model.hasOutput && model.destination == .window
              && !VideoSurface.painted.contains(63) && !VideoSurface.painted.contains(64),
              "removing HDMI ends both feeds and rejects queued frames")
        model.setSharing(.hdmi)
        model.start()
        await flush()
        check(!model.canStart && !model.hasOutput && Capture.all.count == count + 2,
              "HDMI-only privacy never opens the meeting window while disconnected")
        NSScreen.screens = [1, 2, 3]
        NSScreen.notify()
        check(!model.canStart && model.needsExternalSelection && model.targetName == model.strings[.chooseDisplay],
              "multiple external displays require an explicit target instead of showing a share window")
        model.chooseTarget(.external(3))
        check(model.canStart && model.destination == .external(3), "selection of a specific HDMI target")
        model.setSharing(.both)
        model.chooseTarget(.both(3))
        model.start()
        let common = await currentStream()
        common.update(.frame(65))
        await flush()
        NSScreen.mirrored = true
        NSScreen.notify()
        common.update(.frame(66))
        await flush()
        check(model.phase == .idle && !model.hasOutput && common.stopped && !VideoSurface.painted.contains(66),
              "mirroring blocks both destinations")
        NSScreen.screens = [1, 2]
        NSScreen.mirrored = false
        NSScreen.notify()
        model.stop()
    }

    private static func checkSharingPolicyChanges(model: Model, mail: AppChoice) async {
        model.setSharing(.screenSharing)
        model.setSharing(.hdmi, for: mail)
        model.chooseTarget(.both(2))
        let before = Capture.all.count
        model.start()
        await waitFor("split before quit") { Capture.all.count == before + 2 }
        let original = Array(Capture.all.suffix(2))
        original[0].update(.frame(71))
        original[1].update(.frame(72))
        await flush()

        // Chat was public only on the second stream. Its exit must invalidate
        // the whole generation, even if the first stream still admits everyone it used to.
        let env = NSWorkspace.shared
        env.runningApplications.removeAll { $0.processIdentifier == 101 }
        original[0].update(.frame(73))
        env.notify(NSWorkspace.didTerminateApplicationNotification)
        original[1].update(.frame(74))
        await flush()
        check(original.allSatisfy(\.stopped) && NSWindow.share?.contentView?.current == nil
              && NSWindow.external?.contentView?.current == nil && !VideoSurface.painted.contains(73)
              && !VideoSurface.painted.contains(74), "a revocation on HDMI alone invalidates both queues")
        env.runningApplications.append(NSRunningApplication(processIdentifier: 111, bundleIdentifier: "org.demo.Chat"))
        env.notify(NSWorkspace.didLaunchApplicationNotification)
        await waitFor("split relaunch") { Capture.all.count == before + 4 }
        let refreshed = Array(Capture.all.suffix(2))
        check(refreshed[0].policy.hidden.contains(111) && refreshed[1].policy.admits(111, bundle: "org.demo.Chat"),
              "after relaunch the replacement process is hidden only from the intended audience")
        refreshed[0].update(.frame(75))
        refreshed[1].update(.frame(76))
        await flush()
        model.setSharing(.hdmi)
        model.start()
        await flush()
        check(model.phase == .blackout && !model.canStart && model.hasOutput && refreshed.allSatisfy(\.stopped)
              && NSWindow.share?.contentView?.current == nil && NSWindow.external?.contentView?.current == nil
              && Capture.all.count == before + 4, "removing every meeting rule prevents unfiltered dual resume")
        model.stop()
        check(!model.hasOutput && model.destination == .external(2) && model.canStart,
              "stopping after a live bulk edit selects only the remaining protected display")
    }
}
