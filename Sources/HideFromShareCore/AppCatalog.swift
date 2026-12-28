import Foundation
import CoreServices

public enum AppScope: String, CaseIterable, Sendable {
    case running, all
}

/// A bundle ID is the identity shared by the selection, installed list and
/// running processes. Only URLs and names cross back from the scanner.
public struct AppChoice: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let url: URL?
    public let running: Bool
    public let aliases: [String]

    public init(id: String, name: String, url: URL? = nil, running: Bool = false, aliases: [String] = []) {
        self.id = BundleID.key(id)
        self.name = name
        self.url = url
        self.running = running
        let filename = url?.deletingPathExtension().lastPathComponent ?? ""
        self.aliases = Set(aliases + [filename]).subtracting(["", name]).sorted()
    }

    public func matches(_ text: String) -> Bool {
        matchesQuery(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func matching(_ text: String, in apps: [AppChoice]) -> [AppChoice] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? apps : apps.filter { $0.matchesQuery(query) }
    }

    private func matchesQuery(_ query: String) -> Bool {
        return query.isEmpty || name.localizedStandardContains(query)
            || aliases.contains(where: { $0.localizedStandardContains(query) })
            || id.localizedCaseInsensitiveContains(query)
    }

    public static func combine(installed: [AppChoice], running: [AppChoice], selected: Set<String>) -> [AppChoice] {
        let selected = BundleID.keys(selected)
        var unique = [String: AppChoice]()
        for app in installed + running {
            guard !app.id.isEmpty else { continue }
            if let existing = unique[app.id] {
                let primary = app.running && !existing.running ? app : existing
                unique[app.id] = AppChoice(id: app.id, name: primary.name,
                    url: primary.url ?? existing.url ?? app.url, running: app.running || existing.running,
                    aliases: existing.aliases + app.aliases + [app.name, existing.name])
            } else {
                unique[app.id] = app
            }
        }
        return unique.values.sorted {
            if selected.contains($0.id) != selected.contains($1.id) { return selected.contains($0.id) }
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }
}

public enum AppCatalog {
    public static var applicationFolders: [URL] {
        FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask, .systemDomainMask])
            + [URL(fileURLWithPath: "/System/Library/CoreServices/Applications", isDirectory: true)]
    }

    /// Run off the main thread. Direct enumeration also works with disabled,
    /// stale, or partial Spotlight indexing. Never walk the user's home tree.
    public static func scan(excluding ownID: String, roots: [URL] = applicationFolders,
                            useSpotlight: Bool = true) -> [AppChoice] {
        let ownID = BundleID.key(ownID)
        let manager = FileManager.default
        var found = [AppChoice]()
        var paths = Set<String>()
        for root in roots {
            guard let urls = manager.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in urls {
                if Task.isCancelled { return [] }
                guard url.pathExtension.lowercased() == "app" else { continue }
                urls.skipDescendants()
                if paths.insert(url.path).inserted, let record = readApp(at: url), record.id != ownID {
                    found.append(record)
                }
            }
        }
        if useSpotlight { found += indexedApps(skipping: paths, excluding: ownID) }
        return AppChoice.combine(installed: found, running: [], selected: [])
    }

    public static func readApp(at url: URL) -> AppChoice? {
        guard url.pathExtension.lowercased() == "app",
              let info = plist(at: url.appendingPathComponent("Contents/Info.plist")),
              let id = info["CFBundleIdentifier"] as? String, !id.isEmpty,
              info["LSBackgroundOnly"] as? Bool != true else { return nil }
        let displayName = FileManager.default.displayName(atPath: url.path)
        let name = displayName.lowercased().hasSuffix(".app") ? String(displayName.dropLast(4)) : displayName
        let resources = url.appendingPathComponent("Contents/Resources", isDirectory: true)
        let table = plist(at: resources.appendingPathComponent("InfoPlist.loctable"))
        var aliases = names(from: info)
        for language in AppLanguage.supported.map(\.rawValue) {
            let localized = table?[language] as? [String: Any]
                ?? plist(at: resources.appendingPathComponent(language + ".lproj/InfoPlist.strings"))
            if let localized { aliases += names(from: localized) }
        }
        return AppChoice(id: id, name: name, url: url, aliases: aliases)
    }

    private static func names(from info: [String: Any]) -> [String] {
        ["CFBundleDisplayName", "CFBundleName"].compactMap { info[$0] as? String }
            + (info["CFBundleAlternateNames"] as? [String] ?? [])
    }

    private static func plist(at url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    /// Spotlight supplies metadata for applications outside the standard
    /// locations without opening documents or recursively visiting other folders.
    private static func indexedApps(skipping known: Set<String>, excluding ownID: String) -> [AppChoice] {
        let filter = "kMDItemContentType == \"com.apple.application-bundle\""
        guard let query = MDQueryCreate(nil, filter as CFString, nil, nil),
              let scope = kMDQueryScopeComputerIndexed else { return [] }
        MDQuerySetSearchScope(query, [scope] as CFArray, 0)
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        defer { MDQueryStop(query) }
        var results = [AppChoice]()
        for index in 0..<MDQueryGetResultCount(query) {
            if Task.isCancelled { return [] }
            guard let raw = MDQueryGetResultAtIndex(query, index) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String,
                  !known.contains(path), acceptsIndexedPath(path),
                  let id = MDItemCopyAttribute(item, kMDItemCFBundleIdentifier) as? String,
                  !id.isEmpty, BundleID.key(id) != ownID else { continue }
            let url = URL(fileURLWithPath: path, isDirectory: true)
            let label = MDItemCopyAttribute(item, kMDItemDisplayName) as? String
                ?? url.deletingPathExtension().lastPathComponent
            let aliases = MDItemCopyAttribute(item, "kMDItemAlternateNames" as CFString) as? [String] ?? []
            results.append(AppChoice(id: id, name: label, url: url, aliases: aliases))
        }
        return results
    }

    static func acceptsIndexedPath(_ path: String) -> Bool {
        let lower = path.lowercased()
        guard lower.hasSuffix(".app"), !lower.contains(".app/"), !lower.contains("/."),
              !lower.contains("/library/caches/"), !lower.contains("/library/developer/"),
              !lower.contains("/library/containers/"), !lower.contains("/contents/helpers/"),
              !lower.contains("/node_modules/"), !lower.contains(".framework/"),
              !lower.hasPrefix("/private/"), !lower.hasPrefix("/system/volumes/") else { return false }
        if lower.hasPrefix("/system/library/") {
            return lower.hasPrefix("/system/library/coreservices/applications/")
                || lower == "/system/library/coreservices/finder.app"
        }
        return true
    }
}
