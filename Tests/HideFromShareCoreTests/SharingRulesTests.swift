import XCTest
@testable import HideFromShareCore

final class SharingRulesTests: XCTestCase {
    func testOutputAvailabilityMatchesEveryConstructedPlan() {
        for a in [nil] + SharingScope.allCases.map(Optional.some) {
            for b in [nil] + SharingScope.allCases.map(Optional.some) {
                var rules = SharingRules()
                if let a { rules.select("a"); rules.set(a, for: "a") }
                if let b { rules.select("b"); rules.set(b, for: "b") }
                for target in [OutputSelection.window, .external(7), .both(7)] {
                    XCTAssertEqual(rules.covers(target), !rules.feeds(for: target).isEmpty)
                }
                XCTAssertEqual(rules.count, rules.selected.count)
                XCTAssertEqual(rules.isEmpty, rules.selected.isEmpty)
            }
        }
    }

    func testLegacyRulesAndInvalidMetadataFailClosed() {
        let saved = ["Chat": "screenSharing", "chat": "hdmi", "MAIL": "invalid",
                     "removed": "hdmi", "work": "screenSharing"]
        let rules = SharingRules(selected: ["CHAT", "Mail", "editor", "work"], savedScopes: saved,
                                 defaultScope: .hdmi)
        XCTAssertEqual(rules.selected, ["chat", "mail", "editor", "work"])
        XCTAssertEqual(rules.scope(for: "chat"), .both)
        XCTAssertEqual(rules.scope(for: "MAIL"), .both)
        XCTAssertEqual(rules.scope(for: "Editor"), .both)
        XCTAssertEqual(rules.scope(for: "WORK"), .screenSharing)
        XCTAssertNil(rules.scope(for: "removed"))
        XCTAssertNil(rules.commonScope)
    }

    func testGlobalAndIndividualChangesSurviveSerialization() {
        var rules = SharingRules()
        rules.select("Chat")
        rules.applyToAll(.hdmi)
        rules.select("Mail")
        XCTAssertEqual(rules.commonScope, .hdmi)
        rules.set(.screenSharing, for: "CHAT")
        rules.select("chat")
        XCTAssertEqual(rules.scope(for: "chat"), .screenSharing)
        XCTAssertEqual(rules.scope(for: "Mail"), .hdmi)
        XCTAssertNil(rules.commonScope)
        XCTAssertEqual(rules, SharingRules(selected: rules.selected, savedScopes: rules.savedScopes,
                                           defaultScope: rules.defaultScope))
        rules.remove("CHAT")
        XCTAssertNil(rules.savedScopes["chat"])
        rules.select("CHAT")
        XCTAssertEqual(rules.scope(for: "CHAT"), .hdmi)
        rules.applyToAll(.both)
        XCTAssertEqual(rules.defaultScope, .both)
        XCTAssertEqual(rules.commonScope, .both)
    }

    func testEveryCombinationRoutesExclusionsToTheCorrectAudience() {
        for chat in SharingScope.allCases {
            for mail in SharingScope.allCases {
                var rules = SharingRules(selected: ["chat", "mail", "always"])
                rules.set(chat, for: "chat")
                rules.set(mail, for: "mail")
                let screen: Set<String> = Set(["always"] + (chat == .hdmi ? [] : ["chat"]) + (mail == .hdmi ? [] : ["mail"]))
                let hdmi: Set<String> = Set(["always"] + (chat == .screenSharing ? [] : ["chat"]) + (mail == .screenSharing ? [] : ["mail"]))
                let both = rules.feeds(for: .both(7))
                XCTAssertEqual(both.count, hdmi == screen ? 1 : 2)
                XCTAssertEqual(both.filter { $0.destinations.contains(.window) }.map(\.protected), [screen])
                XCTAssertEqual(both.filter { $0.destinations.contains(.external(7)) }.map(\.protected), [hdmi])
                XCTAssertEqual(rules.feeds(for: .window).map(\.protected), [screen])
                XCTAssertEqual(rules.feeds(for: .external(7)).map(\.protected), [hdmi])
            }
        }
    }

    func testNoUnprotectedFallbackOnEitherOutput() {
        var rules = SharingRules()
        XCTAssertTrue(rules.feeds(for: .window).isEmpty)
        XCTAssertTrue(rules.feeds(for: .both(2)).isEmpty)
        rules.select("private")
        rules.applyToAll(.screenSharing)
        XCTAssertTrue(rules.feeds(for: .external(2)).isEmpty)
        XCTAssertTrue(rules.feeds(for: .both(2)).isEmpty)
        XCTAssertEqual(rules.feeds(for: .window).count, 1)
        rules.applyToAll(.hdmi)
        XCTAssertTrue(rules.feeds(for: .window).isEmpty)
        XCTAssertTrue(rules.feeds(for: .both(2)).isEmpty)
        XCTAssertEqual(rules.feeds(for: .external(2)).count, 1)
    }

    func testSimultaneousOutputRequiresIndependentDisplays() {
        let dual = OutputSelection.both(2)
        XCTAssertTrue(dual.canPresent(from: 1, connected: [1, 2], mirrored: false))
        XCTAssertFalse(dual.canPresent(from: 1, connected: [1, 2], mirrored: true))
        XCTAssertFalse(dual.canPresent(from: 2, connected: [1, 2], mirrored: false))
        XCTAssertFalse(dual.canPresent(from: 1, connected: [1], mirrored: false))
        XCTAssertFalse(dual.canPresent(from: 1, connected: [2], mirrored: false))
    }
}
