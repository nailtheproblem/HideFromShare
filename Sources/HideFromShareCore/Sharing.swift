import CoreGraphics
import Foundation

/// Which audience must not see an app. This is independent of which
/// physical outputs the presenter chooses to start.
public enum SharingScope: String, CaseIterable, Sendable {
    case both, screenSharing, hdmi

    public func covers(_ target: Destination) -> Bool {
        switch (self, target) {
        case (.both, _), (.screenSharing, .window), (.hdmi, .external): return true
        default: return false
        }
    }
}

/// A session may have one share window and at most one external display.
public enum OutputSelection: Equatable, Sendable {
    case window, external(CGDirectDisplayID), both(CGDirectDisplayID)

    public var destinations: [Destination] {
        switch self {
        case .window: return [.window]
        case .external(let id): return [.external(id)]
        case .both(let id): return [.window, .external(id)]
        }
    }

    public var externalID: CGDirectDisplayID? {
        switch self {
        case .window: return nil
        case .external(let id), .both(let id): return id
        }
    }

    public var includesWindow: Bool { destinations.contains(.window) }

    public func canPresent(from source: CGDirectDisplayID, connected: Set<CGDirectDisplayID>,
                           mirrored: Bool) -> Bool {
        destinations.allSatisfy { $0.canPresent(from: source, connected: connected, mirrored: mirrored) }
    }
}

public struct SharingRules: Equatable, Sendable {
    public struct Feed: Equatable, Sendable {
        public let destinations: [Destination]
        public let protected: Set<String>
    }

    public private(set) var defaultScope: SharingScope
    private var rules: [String: SharingScope] = [:]

    /// The existing protectedBundles list remains the membership authority.
    /// Missing, conflicting or unknown scopes always protect both outputs.
    public init(selected: Set<String> = [], savedScopes: [String: String] = [:], defaultScope: SharingScope = .both) {
        self.defaultScope = defaultScope
        let saved = Dictionary(grouping: savedScopes, by: { BundleID.key($0.key) })
        for id in BundleID.keys(selected) {
            if let group = saved[id], group.count == 1, let entry = group.first {
                rules[id] = SharingScope(rawValue: entry.value) ?? .both
            } else {
                rules[id] = .both
            }
        }
    }

    public var selected: Set<String> { Set(rules.keys) }
    public var isEmpty: Bool { rules.isEmpty }
    public var count: Int { rules.count }
    public var savedScopes: [String: String] { rules.mapValues(\.rawValue) }
    public var commonScope: SharingScope? {
        guard let first = rules.values.first else { return defaultScope }
        return rules.values.allSatisfy { $0 == first } ? first : nil
    }

    public func scope(for id: String) -> SharingScope? { rules[BundleID.key(id)] }

    public mutating func select(_ id: String) {
        let key = BundleID.key(id)
        if !key.isEmpty, rules[key] == nil { rules[key] = defaultScope }
    }

    public mutating func remove(_ id: String) { rules.removeValue(forKey: BundleID.key(id)) }

    public mutating func set(_ scope: SharingScope, for id: String) {
        let key = BundleID.key(id)
        if rules[key] != nil { rules[key] = scope }
    }

    public mutating func applyToAll(_ scope: SharingScope) {
        defaultScope = scope
        rules = rules.mapValues { _ in scope }
    }

    public func protected(on target: Destination) -> Set<String> {
        Set(rules.compactMap { $0.value.covers(target) ? $0.key : nil })
    }

    /// The controls only need to know whether the output is safe to offer.
    /// Materialize the actual filter sets only when preparing a stream.
    public func covers(_ output: OutputSelection) -> Bool {
        output.destinations.allSatisfy { target in
            rules.values.contains { $0.covers(target) }
        }
    }

    /// Never send an unfiltered feed to an output without a matching rule.
    /// Matching sets (including apps that have not launched yet) can share
    /// one stream. Distinct sets must be evaluated independently before
    /// deciding if the currently running processes can share a stream.
    public func feeds(for output: OutputSelection) -> [Feed] {
        var feeds: [Feed] = []
        for target in output.destinations {
            let exclusions = protected(on: target)
            guard !exclusions.isEmpty else { return [] }
            if let first = feeds.first, first.protected == exclusions {
                return [Feed(destinations: output.destinations, protected: exclusions)]
            }
            feeds.append(Feed(destinations: [target], protected: exclusions))
        }
        return feeds
    }
}
