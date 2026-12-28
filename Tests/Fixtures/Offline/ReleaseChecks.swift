import Foundation
import HideFromShareCore

extension ModelChecks {
    static func checkReleaseTransitions() async {
        NSScreen.screens = [1, 2]
        NSScreen.mirrored = false
        let env = NSWorkspace.shared
        let chat = AppChoice(id: "org.fixture.chat", name: "Chat")
        let mail = AppChoice(id: "org.fixture.mail", name: "Mail")
        let later = AppChoice(id: "org.fixture.later", name: "Later")
        env.runningApplications = [
            NSRunningApplication(processIdentifier: 200, bundleIdentifier: "org.fixture.slides"),
            NSRunningApplication(processIdentifier: 201, bundleIdentifier: chat.id),
            NSRunningApplication(processIdentifier: 202, bundleIdentifier: mail.id)
        ]
        let model = Model(defaults: UserDefaults(), scanApps: { [] })
        model.observe()
        model.toggle(chat)
        model.toggle(mail)
        model.start()
        let first = await currentStream()
        first.update(.frame(81))
        await flush()
        first.update(.frame(82))
        model.toggle(chat)
        first.update(.frame(83))
        await flush()
        check(model.phase == .blackout && model.canStart && first.stopped && VideoSurface.pixel == nil
              && !VideoSurface.painted.contains(82) && !VideoSurface.painted.contains(83),
              "unchecking one of multiple hidden apps requires explicit resume")
        model.start()
        let resumed = await currentStream()
        resumed.update(.frame(84))
        await flush()
        check(model.phase == .ready && resumed.policy.admits(201, bundle: chat.id)
              && resumed.policy.hidden == [202], "resume discloses only the deliberately unchecked app")
        model.toggle(chat)
        let stricter = await currentStream()
        stricter.update(.frame(85))
        await flush()
        check(stricter.policy.hidden == [201, 202] && model.phase == .ready && resumed.stopped,
              "adding protection replaces the active filter immediately")
        model.toggle(later)
        await flush()
        check(!stricter.stopped && model.phase == .ready && VideoSurface.pixel == 85,
              "preselecting a stopped app preserves an identical active filter")
        model.stop()
        model.setSharing(.screenSharing, for: later)
        model.chooseTarget(.both(2))
        let initialCount = Capture.all.count
        model.start()
        let combined = await currentStream()
        await flush()
        check(Capture.all.count == initialCount + 1, "a stopped app alone does not require a second stream")
        combined.update(.frame(86))
        await flush()
        check(NSWindow.share?.contentView?.current == 86 && NSWindow.external?.contentView?.current == 86,
              "equivalent live policies deliver one frame to both outputs")
        let beforeLaunch = Capture.all.count
        env.runningApplications.append(NSRunningApplication(processIdentifier: 203, bundleIdentifier: later.id))
        env.notify(NSWorkspace.didLaunchApplicationNotification)
        await waitFor("the preselected app launches") { Capture.all.count >= beforeLaunch + 2 }
        let split = Array(Capture.all.suffix(2))
        combined.update(.frame(87))
        split[0].update(.frame(88))
        split[1].update(.frame(89))
        await flush()
        check(combined.stopped && !VideoSurface.painted.contains(87)
              && split[0].policy.hidden.contains(203) && split[1].policy.admits(203, bundle: later.id)
              && NSWindow.share?.contentView?.current == 88 && NSWindow.external?.contentView?.current == 89,
              "a newly launched app splits filters without leaking the previous generation")
        let beforeExit = Capture.all.count
        env.runningApplications.removeAll { $0.processIdentifier == 203 }
        env.notify(NSWorkspace.didTerminateApplicationNotification)
        split[1].update(.frame(90))
        await flush()
        check(split.allSatisfy(\.stopped) && !VideoSurface.painted.contains(90),
              "both old streams are invalidated before merging")
        let merged = await currentStream()
        merged.update(.frame(91))
        await flush()
        check(Capture.all.count == beforeExit + 1 && NSWindow.share?.contentView?.current == 91
              && NSWindow.external?.contentView?.current == 91, "the streams merge again after exit")
        model.stop()
        await checkPermissionsAndDisplays(model: model, chat: chat)
    }

    private static func checkPermissionsAndDisplays(model: Model, chat: AppChoice) async {
        model.chooseTarget(.window)
        let before = Capture.all.count
        ScreenPermission.allowed = false
        ScreenPermission.request = { false }
        model.start()
        check(model.phase == .permission && !model.hasOutput && Capture.all.count == before,
              "a denied permission cannot start a stream")
        model.setSharing(.hdmi)
        check(model.phase == .idle && model.destination == .external(2) && !model.hasOutput,
              "changing to a different output after permission denial returns to the picker")
        model.setSharing(.both)
        model.chooseTarget(.window)
        ScreenPermission.request = {
            model.toggle(chat)
            return true
        }
        model.start()
        await flush()
        check(!model.hasOutput && Capture.all.count == before,
              "permission granted for an outdated selection never starts a stream")
        ScreenPermission.request = {
            NSScreen.screens = [1, 2, 3]
            return true
        }
        model.start()
        await flush()
        check(!model.hasOutput && Capture.all.count == before && model.displays.count == 3,
              "a display change inside the permission prompt invalidates the request")
        ScreenPermission.allowed = true
        ScreenPermission.request = nil
        model.start()
        model.start()
        let first = await currentStream()
        first.update(.frame(92))
        await flush()
        let window = NSWindow.share
        check(model.phase == .ready && Capture.all.count == before + 1 && window?.contentView?.current == 92,
              "retry starts only one stream after permission is granted")
        NSScreen.screens = [1, 2]
        NSScreen.notify()
        first.update(.frame(93))
        await flush()
        check(model.phase == .blackout && first.stopped && NSWindow.share === window
              && window?.contentView?.current == nil && !VideoSurface.painted.contains(93),
              "unplugging an unrelated display preserves the blacked-out meeting window")
        model.start()
        let next = await currentStream()
        next.update(.frame(94))
        await flush()
        check(model.phase == .ready && NSWindow.share === window && window?.contentView?.current == 94,
              "resume retains the window chosen in the meeting app")
        model.stop()
    }
}
