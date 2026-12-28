import Foundation
import XCTest
@testable import HideFromShareCore

final class AppCatalogTests: XCTestCase {
    private func makeApp(_ path: String, id: String, in root: URL, background: Bool = false) throws -> URL {
        let bundle = root.appendingPathComponent(path)
        let contents = bundle.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let info: [String: Any] = ["CFBundleIdentifier": id, "CFBundlePackageType": "APPL",
                                   "LSBackgroundOnly": background]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        return bundle
    }

    func testDiscoveryWithoutSpotlight() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let notes = try makeApp("Utilities/Notes.app", id: "test.notes", in: root)
        _ = try makeApp("Copies/Notes Beta.app", id: "test.notes", in: root)
        _ = try makeApp("HideFromShare.app", id: "app.garim.mac", in: root)
        _ = try makeApp("Agent.app", id: "test.agent", in: root, background: true)
        _ = try makeApp("Contents/Helpers/Renderer.app", id: "test.helper", in: notes)
        _ = try makeApp("Second.app", id: "test.second", in: root)
        let resources = notes.appendingPathComponent("Contents/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        let table = ["ko": ["CFBundleDisplayName": "메모"], "ja": ["CFBundleName": "メモ"],
                     "zh-Hans": ["CFBundleDisplayName": "备忘录"], "zh-Hant": ["CFBundleDisplayName": "備忘錄"]]
        try PropertyListSerialization.data(fromPropertyList: table, format: .binary, options: 0)
            .write(to: resources.appendingPathComponent("InfoPlist.loctable"))
        let apps = AppCatalog.scan(excluding: "app.garim.mac", roots: [root], useSpotlight: false)
        XCTAssertEqual(apps.count, 2)
        XCTAssertEqual(Set(apps.map(\.id)), ["test.notes", "test.second"])
        let result = try XCTUnwrap(apps.first { $0.id == "test.notes" })
        XCTAssertTrue(result.matches("  메모  "))
        for alias in ["メモ", "备忘录", "備忘錄"] { XCTAssertTrue(result.matches(alias)) }
        XCTAssertTrue(result.matches("nOtES"))
        XCTAssertTrue(result.matches("test.notes"))
        XCTAssertTrue(result.matches("Beta"))
        XCTAssertFalse(result.matches("other"))
        XCTAssertFalse(result.running)
    }

    func testListSearchKeepsOrderAndMatchesLocalizedNamesAndIDs() {
        let apps = [
            AppChoice(id: "org.mail", name: "Mail", aliases: ["메일", "メール"]),
            AppChoice(id: "org.inbox", name: "Mail Archive"),
            AppChoice(id: "org.notes", name: "Notes")
        ]
        for term in ["", " \t\n", " MAIL  ", "  메일 ", "メール", "org.inbox", "missing"] {
            XCTAssertEqual(AppChoice.matching(term, in: apps), apps.filter { $0.matches(term) })
        }
    }

    func testLiveStateOverridesOnlyTheMatchingBundle() {
        let installed = AppChoice(id: "app.one", name: "First", aliases: ["첫 앱"])
        let other = AppChoice(id: "app.two", name: "First")
        let live = AppChoice(id: "app.one", name: "One", running: true)
        let runningOnly = AppChoice(id: "app.three", name: "Third", running: true)
        let opened = AppChoice.combine(installed: [installed, other], running: [live, live, runningOnly],
                                       selected: ["app.two"])
        XCTAssertEqual(opened.count, 3)
        XCTAssertEqual(opened.first?.id, "app.two")
        XCTAssertEqual(Set(opened.filter(\.running).map(\.id)), ["app.one", "app.three"])
        let first = opened.first { $0.id == "app.one" }
        XCTAssertEqual(first?.name, "One")
        XCTAssertEqual(first?.matches("첫 앱"), true)
        XCTAssertEqual(first?.matches("first"), true)
        let closed = AppChoice.combine(installed: [installed, other], running: [], selected: ["app.one"])
        XCTAssertTrue(closed.allSatisfy { !$0.running })
        XCTAssertEqual(closed.first?.id, "app.one")
    }

    func testSpotlightLocationFiltering() {
        for path in ["/Users/test/Development/An App.app", "/Volumes/Work/Tools/Tool.app",
                     "/System/Library/CoreServices/Finder.app", "/Users/test/Applications/Apps.localized/Test.app"] {
            XCTAssertTrue(AppCatalog.acceptsIndexedPath(path), path)
        }
        for path in ["/A.app/Contents/Helpers/Service.app", "/Users/test/.Trash/Old.app",
                     "/Library/Caches/Cached.app", "/System/Library/Frameworks/Service.app",
                     "/Applications/Thing.txt", "/Library/Developer/Simulator/App.app"] {
            XCTAssertFalse(AppCatalog.acceptsIndexedPath(path), path)
        }
    }

    func testPreselectedAppIsNeverAdmittedWhenItOpens() {
        let selected: Set<String> = ["com.example.offline"]
        let open = [AppIdentity(1, "com.example.public")]
        let before = CapturePolicy(processes: open, protected: selected, ownPID: 3, ownBundle: "app.garim.mac")
        XCTAssertFalse(before.admits(2, bundle: "com.example.offline"))
        let after = CapturePolicy(processes: open + [AppIdentity(2, "com.example.offline")],
                                  protected: selected, ownPID: 3, ownBundle: "app.garim.mac")
        XCTAssertFalse(after.admits(2, bundle: "com.example.offline"))
        XCTAssertTrue(after.hidden.contains(2))
        XCTAssertTrue(after.admits(1, bundle: "com.example.public"))
    }
}
