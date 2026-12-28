import CoreGraphics
import XCTest
@testable import HideFromShareCore

final class SharingSafetyTests: XCTestCase {
    private func policy(_ processes: [AppIdentity], protected: Set<String> = ["org.Demo.Secret"]) -> CapturePolicy {
        CapturePolicy(processes: processes, protected: protected, ownPID: 999, ownBundle: "app.garim.mac")
    }

    func testStoredSelectionAppliesAcrossRelaunchAndPIDReuse() {
        let first = policy([AppIdentity(10, "org.Demo.Secret"), AppIdentity(20, "org.public")])
        XCTAssertFalse(first.admits(10, bundle: "org.Demo.Secret"))
        XCTAssertFalse(first.admits(20, bundle: "ORG.DEMO.SECRET"))
        XCTAssertFalse(first.admits(30, bundle: "org.demo.secret"))
        let next = policy([AppIdentity(10, "org.public"), AppIdentity(20, "ORG.DEMO.SECRET"),
                           AppIdentity(30, "org.demo.secret")])
        XCTAssertEqual(next.hidden, [20, 30])
        XCTAssertFalse(next.admits(20, bundle: "ORG.DEMO.SECRET"))
        XCTAssertFalse(next.admits(30, bundle: "org.demo.secret"))
        XCTAssertTrue(next.admits(10, bundle: "org.public"))
        XCTAssertFalse(next.admits(10, bundle: "org.Demo.Secret"))
    }

    func testBundleOwnerLookupMatchesFullComponentBoundariesForLargeSelections() {
        let samples = ["app", "APP.MAIL", "app.mail.Helper.Renderer", "app.mailed",
                       "app.mail-tools", "app.mail2.helper", "extra.item.5", "extra.item.52.Helper",
                       "extra.item.520.Helper", "unrelated.team.app.mail", "CHAT.Worker"]
        let processes = samples.enumerated().map { AppIdentity(pid_t($0.offset + 1), $0.element) }
        for count in [0, 1, 2, 7, 8, 9, 20, 100] {
            let protected = Set((["app.mail", "chat"] + (0..<100).map { "extra.item.\($0)" }).prefix(count))
            let actual = policy(processes, protected: protected)
            for app in processes {
                let hidden = protected.contains { app.bundle == $0 || app.bundle.hasPrefix($0 + ".") }
                XCTAssertEqual(actual.hidden.contains(app.pid), hidden)
                XCTAssertEqual(actual.admits(app.pid, bundle: app.bundle), !hidden)
            }
        }
    }

    func testMixedCaseHelperAndSimilarPublicNames() {
        let rules = policy([
            AppIdentity(1, "org.demo.secret.Helper.Renderer"), AppIdentity(2, "ORG.DEMO.Secret.Agent", regular: false),
            AppIdentity(3, "org.demo.secretary"), AppIdentity(4, "org.demo.secret-tools"),
            AppIdentity(5, "org.demo"), AppIdentity(6, "org.other.secret"),
            AppIdentity(7, "org.Demo.Public"), AppIdentity(8, "org.other.agent", regular: false)
        ])
        XCTAssertEqual(rules.hidden, [1, 2])
        XCTAssertFalse(rules.admits(1, bundle: "org.demo.secret.Helper.Renderer"))
        for (pid, name) in [(3, "org.demo.secretary"), (4, "org.demo.secret-tools"),
                            (5, "org.demo"), (6, "org.other.secret"), (7, "org.demo.PUBLIC")] {
            XCTAssertTrue(rules.admits(pid_t(pid), bundle: name), name)
        }
        XCTAssertFalse(rules.admits(8, bundle: "org.other.agent"))
        XCTAssertFalse(rules.admits(7, bundle: "org.demo.secretary"))
    }

    func testOwnAndSystemIdentitiesStayOutOfPublicList() {
        let rules = policy([
            AppIdentity(999, "org.public"), AppIdentity(2, "APP.GARIM.MAC"),
            AppIdentity(3, "App.Garim.Mac.Viewer"), AppIdentity(4, "com.apple.NotificationCenterUI"),
            AppIdentity(5, "com.apple.WindowManager"), AppIdentity(6, "app.garim.macos"),
            AppIdentity(7, "com.apple.DockTools"), AppIdentity(8, ""), AppIdentity(0, "org.public")
        ])
        XCTAssertEqual(Set(rules.visible.keys), [6, 7])
    }

    func testCatalogCoalescesLiveAndStoredVersionsOfOneApp() throws {
        let installed = AppChoice(id: "org.Demo.Secret", name: "비공개")
        let live = AppChoice(id: "ORG.demo.SECRET", name: "Vault", running: true)
        let items = AppChoice.combine(installed: [installed, AppChoice(id: "org.other", name: "AAA")],
                                      running: [live], selected: ["org.demo.secret"])
        XCTAssertEqual(items.count, 2)
        let result = try XCTUnwrap(items.first)
        XCTAssertTrue(result.running)
        XCTAssertEqual(result.name, "Vault")
        XCTAssertTrue(result.matches("비공개"))
        XCTAssertTrue(result.matches("org.Demo.Secret"))
    }

    func testMixedCaseProtectedWindowUnderPublicForeground() {
        let rules = policy([AppIdentity(11, "org.demo.secret"), AppIdentity(12, "org.demo.secretary")])
        let display = CGRect(x: -160, y: 120, width: 160, height: 90)
        let publicHalf = CGRect(x: -160, y: 120, width: 80, height: 90)
        let masks = Geometry.regions(frontToBack: [WindowRegion(12, publicHalf), WindowRegion(11, display)],
                                     policy: rules, display: display, pixels: CGSize(width: 320, height: 180))
        XCTAssertEqual(masks, [CGRect(x: 160, y: 0, width: 160, height: 180)])
    }

    func testHelperOwnershipUsesWholeAppDirectoriesAndBothURLs() {
        let parent = URL(fileURLWithPath: "/Synthetic/Secret.APP", isDirectory: true)
        let publicRoot = URL(fileURLWithPath: "/Synthetic/Secret.APP-copy.app", isDirectory: true)
        let embedded = parent.appendingPathComponent("Contents/Helpers/Tool.app", isDirectory: true)
        let processes = [
            AppIdentity(1, "org.third.tool", bundleURL: embedded),
            AppIdentity(2, "org.third.view", executableURL: embedded.appendingPathComponent("Contents/MacOS/View")),
            AppIdentity(3, "", regular: false, executableURL: parent.appendingPathComponent("Contents/MacOS/Worker")),
            AppIdentity(4, "org.public", bundleURL: publicRoot),
            AppIdentity(5, "org.other.tool", bundleURL: publicRoot.appendingPathComponent("Contents/Tools/Tool.app")),
            AppIdentity(6, "org.demo.secret", bundleURL: parent),
            AppIdentity(7, "org.other.view", bundleURL: parent,
                        executableURL: parent.appendingPathComponent("Contents/MacOS/OtherView"))
        ]
        for snapshot in [processes, processes.reversed()] {
            let rules = policy(snapshot)
            XCTAssertEqual(rules.hidden, [1, 2, 3, 6, 7])
            XCTAssertEqual(Set(rules.visible.keys), [4, 5])
        }
    }

    func testUnknownHostDoesNotGrantAccessAndOldLocationDoesNotHideAReplacement() {
        let url = URL(fileURLWithPath: "/Synthetic/Original.app", isDirectory: true)
        let helper = AppIdentity(1, "org.unrelated.helper", bundleURL: url.appendingPathComponent("Contents/Extra.app"))
        XCTAssertFalse(policy([helper]).admits(1, bundle: "org.unrelated.helper"))
        let rule = AppChoice(id: "org.demo.SECRET", name: "Private", url: url)
        let stopped = CapturePolicy(processes: [helper], protected: [rule.id], ownPID: 999, ownBundle: "me",
                                    knownApps: [rule])
        XCTAssertEqual(stopped.hidden, [1])
        let replacement = AppIdentity(2, "org.public", bundleURL: url,
                                      executableURL: url.appendingPathComponent("Contents/MacOS/Office"))
        let fresh = CapturePolicy(processes: [replacement], protected: [rule.id], ownPID: 999, ownBundle: "me",
                                  knownApps: [rule])
        XCTAssertTrue(fresh.admits(2, bundle: "org.public"))
    }

    func testOnlyLossOfAnExistingGrantRequiresImmediateRevocation() {
        let prior = policy([AppIdentity(1, "org.public"), AppIdentity(2, "org.demo.secret")])
        XCTAssertFalse(policy([AppIdentity(1, "ORG.PUBLIC"), AppIdentity(3, "org.new")]).revokesAccess(from: prior))
        XCTAssertTrue(policy([AppIdentity(1, "org.demo.secret")]).revokesAccess(from: prior))
        XCTAssertTrue(policy([AppIdentity(1, "org.other")]).revokesAccess(from: prior))
        XCTAssertTrue(policy([AppIdentity(1, "org.public", regular: false)]).revokesAccess(from: prior))
        XCTAssertTrue(policy([]).revokesAccess(from: prior))
    }
}
