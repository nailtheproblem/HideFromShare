import Foundation
import XCTest
@testable import HideFromShareCore

final class LocalizationTests: XCTestCase {
    func testLanguageResolution() {
        XCTAssertEqual(AppLanguage.system.resolved(preferred: ["de-DE", "ko-KR", "en"]), .korean)
        XCTAssertEqual(AppLanguage.system.resolved(preferred: ["en-GB", "ko-KR"]), .english)
        XCTAssertEqual(AppLanguage.system.resolved(preferred: ["ja_JP"]), .japanese)
        XCTAssertEqual(AppLanguage.system.resolved(preferred: ["zh-CN"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.system.resolved(preferred: ["zh-Hans-TW"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.system.resolved(preferred: ["zh-Hant"]), .traditionalChinese)
        XCTAssertEqual(AppLanguage.system.resolved(preferred: ["zh-TW"]), .traditionalChinese)
        XCTAssertEqual(AppLanguage.system.resolved(preferred: ["zh-HK"]), .traditionalChinese)
        XCTAssertEqual(AppLanguage.system.resolved(preferred: ["fr-FR"]), .english)
        XCTAssertEqual(AppLanguage.system.resolved(preferred: []), .english)
        XCTAssertEqual(AppLanguage.korean.resolved(preferred: ["ja-JP"]), .korean)
    }

    func testAllTranslationsIncludeEveryKeyAndPlaceholder() throws {
        let expected = Set(AppStrings.Key.allCases.map(\.rawValue))
        let formats: Set<AppStrings.Key> = [.openApp, .quitApp, .hideApp, .selectedMany, .permission,
                                             .shareTitle, .shareOnly, .presenting, .meetingHelp,
                                             .bothTarget, .bothReady]
        for language in AppLanguage.supported {
            let table = try XCTUnwrap(AppStrings.tables[language], language.rawValue)
            XCTAssertEqual(Set(table.keys), expected, language.rawValue)
            for key in AppStrings.Key.allCases {
                let value = try XCTUnwrap(table[key.rawValue])
                XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                XCTAssertEqual(value.components(separatedBy: "%@").count, formats.contains(key) ? 2 : 1,
                               "\(language.rawValue) \(key)")
            }
        }
    }

    func testOutputInstructionsUseTheWindowTitleInEveryLanguage() {
        for language in AppLanguage.supported {
            let strings = AppStrings(language)
            XCTAssertTrue(strings.shareWindowTitle.contains(AppBrand.name))
            for key in [AppStrings.Key.shareOnly, .meetingHelp, .bothReady] {
                XCTAssertTrue(strings.format(key, strings.shareWindowTitle).contains(strings.shareWindowTitle))
            }
            XCTAssertTrue(strings.format(.presenting, "Test 100%@").contains("Test 100%@"))
            XCTAssertTrue(strings.selectionSummary(2).contains("2"))
            XCTAssertTrue(strings.selectionSummary(1).contains("1"))
            XCTAssertEqual(strings.selectionSummary(0), strings[.idle])
            XCTAssertEqual(Set(Redaction.allCases.map(strings.style)).count, Redaction.allCases.count)
            XCTAssertEqual(Set(AppLanguage.allCases.map { $0.label(in: strings) }).count, AppLanguage.allCases.count)
        }
        XCTAssertEqual(AppStrings(.english).shareWindowTitle, "HideFromShare — Share Window")
        XCTAssertTrue(AppStrings(.english).selectionSummary(1).hasPrefix("1 app "))
        XCTAssertTrue(AppStrings(.english).selectionSummary(2).hasPrefix("2 apps "))
    }

    func testPermissionDescriptionsAndDeclaredLocalizations() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func plist(_ relative: String) throws -> [String: Any] {
            let data = try Data(contentsOf: root.appendingPathComponent(relative))
            return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        }
        let metadata = try plist("Resources/Info.plist")
        let languages = try XCTUnwrap(metadata["CFBundleLocalizations"] as? [String])
        XCTAssertEqual(Set(languages), Set(AppLanguage.supported.map(\.rawValue)))
        let key = "NSScreenCaptureUsageDescription"
        for language in languages {
            let entries = try plist("Sources/HideFromShareCore/Resources/\(language).lproj/InfoPlist.strings")
            let description = try XCTUnwrap(entries[key] as? String)
            XCTAssertFalse(description.isEmpty)
            if language == metadata["CFBundleDevelopmentRegion"] as? String {
                XCTAssertEqual(description, metadata[key] as? String)
            }
        }
    }
}
