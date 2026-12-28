import Foundation

public enum AppLanguage: String, CaseIterable, Sendable {
    case system
    case english = "en"
    case korean = "ko"
    case japanese = "ja"
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"

    public static var supported: [Self] { allCases.filter { $0 != .system } }

    // Keep language names readable even if a different option was picked by mistake.
    public func label(in strings: AppStrings) -> String {
        switch self {
        case .system: return strings[.system]
        case .english: return "English"
        case .korean: return "한국어"
        case .japanese: return "日本語"
        case .simplifiedChinese: return "简体中文"
        case .traditionalChinese: return "繁體中文"
        }
    }

    public func resolved(preferred: [String] = Locale.preferredLanguages) -> Self {
        guard self == .system else { return self }
        for identifier in preferred {
            let language = Locale.Language(identifier: identifier)
            if language.languageCode?.identifier == "zh" {
                return language.script?.identifier == "Hant" ? .traditionalChinese : .simplifiedChinese
            }
            if let code = language.languageCode?.identifier, let match = Self(rawValue: code), match != .system {
                return match
            }
        }
        return .english
    }
}

/// Resolve the chosen language independently of the process locale so an
/// open window, its menus and its accessibility labels can update together.
public struct AppStrings: Sendable {
    public enum Key: String, CaseIterable, Sendable {
        case openApp, hideApp, quitApp, hideOthers, showAll, file, closeWindow, edit, undo, cut
        case copy, paste, selectAll, view, fullScreen, window, minimize, zoom, bringToFront
        case statusIdle, statusPermission, statusPreparing, statusReady, statusBlackout, statusError
        case search, searchThisMac, searchAll, clearSearch, loadingApps, help, appsToHide, done
        case appList, running, all, noRunningApps, noInstalledApps, noResults, chooseApp, hidden
        case visible
        case options, addApp, addToHidden, redaction, black, frost, omit, showCursor, source
        case language, system
        case mirroring, idle, selectedOne, selectedMany, permission, preparing, shareOnly
        case presenting, blocked
        case displaySettings, recordingSettings, checkAccess, back, hideAll, resume, retry, showWindow
        case openWindow, showExternal, destination, shareWindow, shareTitle, sharedView, external
        case stop
        case checkTarget, noDisplay, noPublicApps, captureFailed, timeout, interrupted
        case meetings, meetingHelp, projectors, projectorHelp, blackoutHelp, limits, limitsHelp
        case sharing, allSelections, hideOn, both, screenOnly, hdmiOnly, screenShort
        case bothTarget, startBoth, bothReady, screenSummary, hdmiSummary, mixedSummary
        case connectExternal, selectExternal, chooseDisplay, scopeBlocked, shareHelp
    }

    public let language: AppLanguage
    private let table: [String: String]

    public init(_ preference: AppLanguage = .system) {
        language = preference.resolved()
        table = Self.tables[language] ?? [:]
    }

    public subscript(_ key: Key) -> String {
        table[key.rawValue] ?? Self.tables[.english]?[key.rawValue] ?? key.rawValue
    }

    public func format(_ key: Key, _ value: String) -> String {
        self[key].replacingOccurrences(of: "%@", with: value)
    }

    public var shareWindowTitle: String { format(.shareTitle, AppBrand.name) }

    public func selectionSummary(_ count: Int) -> String {
        switch count {
        case 0: return self[.idle]
        case 1: return self[.selectedOne]
        default: return format(.selectedMany, String(count))
        }
    }

    public func scopeName(_ scope: SharingScope, compact: Bool = false) -> String {
        switch scope {
        case .both: return self[.both]
        case .screenSharing: return self[compact ? .screenShort : .screenOnly]
        case .hdmi: return self[.hdmiOnly]
        }
    }

    public func style(_ redaction: Redaction) -> String {
        switch redaction {
        case .black: return self[.black]
        case .frost: return self[.frost]
        case .omit: return self[.omit]
        }
    }

    // The app ships standard lproj folders. SwiftPM uses a separate resource
    // bundle for command-line builds, unit tests and the offline fixtures.
    static let tables: [AppLanguage: [String: String]] = {
        #if HIDEFROMSHARE_BUNDLE
        let bundle = Bundle.main
        #else
        let bundle = Bundle.module
        #endif
        var result: [AppLanguage: [String: String]] = [:]
        for language in AppLanguage.supported {
            guard let resources = bundle.resourceURL else { continue }
            let folder = bundle.localizations.first { $0.lowercased() == language.rawValue.lowercased() }
                ?? language.rawValue
            let url = resources.appendingPathComponent(folder + ".lproj/Localizable.strings")
            guard let data = try? Data(contentsOf: url),
                  let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String]
            else { continue }
            result[language] = values
        }
        return result
    }()
}
