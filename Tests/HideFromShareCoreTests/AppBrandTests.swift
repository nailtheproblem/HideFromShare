import Foundation
import XCTest
@testable import HideFromShareCore

final class AppBrandTests: XCTestCase {
    func testBundleMatchesDisplayAndSharingNamesWithoutChangingDefaultsDomain() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let plist = try Data(contentsOf: root.appendingPathComponent("Resources/Info.plist"))
        let info = try XCTUnwrap(PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any])
        for key in ["CFBundleDisplayName", "CFBundleName", "CFBundleExecutable"] {
            XCTAssertEqual(info[key] as? String, AppBrand.name, key)
        }
        XCTAssertEqual(info["CFBundleIconFile"] as? String, AppBrand.name + ".icns")
        XCTAssertEqual(info["CFBundleIdentifier"] as? String, AppBrand.bundleID)
        XCTAssertEqual(AppBrand.bundleID, "app.garim.mac")
        XCTAssertEqual(AppStrings(.korean).shareWindowTitle, "HideFromShare 공유창")
    }
}
