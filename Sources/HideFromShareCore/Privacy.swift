import Foundation
import CoreGraphics

/// Compare identifiers consistently across saved selections, installed apps,
/// running processes and ScreenCaptureKit. Never fold paths or display names.
public enum BundleID {
    public static func key(_ value: String) -> String { value.lowercased() }

    public static func keys<S: Sequence>(_ values: S) -> Set<String> where S.Element == String {
        Set(values.lazy.map(key).filter { !$0.isEmpty })
    }
}

public enum Redaction: String, CaseIterable, Sendable {
    case black, frost, omit
}

/// Only explicitly eligible foreground applications enter the stream. A
/// missing identity, app launch, agent, notification, or new process is
/// private by default, even between workspace notifications.
public struct AppIdentity: Hashable, Sendable {
    public let pid: pid_t
    public let bundle: String
    public let isRegular: Bool
    fileprivate let package: String?
    fileprivate let hosts: Set<String>

    public init(_ pid: pid_t, _ bundle: String, regular: Bool = true,
                bundleURL: URL? = nil, executableURL: URL? = nil) {
        self.pid = pid
        self.bundle = BundleID.key(bundle)
        self.isRegular = regular
        let package = bundleURL?.standardizedFileURL.path
        self.package = package
        // Only enclosing .app directories are owners. A standalone app
        // replacing an old package at the same path is not its helper.
        var hosts = Set<String>()
        for path in [package, executableURL?.standardizedFileURL.path].compactMap({ $0 }) {
            var start = path.startIndex
            while let end = path.range(of: ".app/", options: .caseInsensitive, range: start..<path.endIndex) {
                let host = String(path[..<end.upperBound].dropLast())
                if host != package { hosts.insert(host) }
                start = end.upperBound
            }
        }
        self.hosts = hosts
    }
}

public struct CapturePolicy: Equatable, Sendable {
    public private(set) var visible: [pid_t: String] = [:]
    public private(set) var hidden: Set<pid_t> = []

    /// Check only complete ID components, so selecting com.example.chat
    /// covers com.example.chat.helper but leaves com.example.charts alone.
    private static func matches(_ bundle: String, in ids: Set<String>, prefixes: [String]) -> Bool {
        guard !ids.isEmpty else { return false }
        if ids.contains(bundle) { return true }
        if !prefixes.isEmpty { return prefixes.contains(where: bundle.hasPrefix) }
        var stem = bundle[...]
        while let separator = stem.lastIndex(of: ".") {
            stem = stem[..<separator]
            if ids.contains(String(stem)) { return true }
        }
        return false
    }

    public init(processes: [AppIdentity], protected: Set<String>, ownPID: pid_t, ownBundle: String,
                knownApps: [AppChoice] = []) {
        let ownBundle = BundleID.key(ownBundle)
        let ownPrefix = ownBundle + "."
        let protected = BundleID.keys(protected)
        // A few precomputed prefixes avoid string slicing for typical lists.
        // For longer lists, look up each ancestor in the set instead.
        let prefixes = protected.count <= 8 ? protected.map { $0 + "." } : []
        let candidates = processes.filter {
            $0.pid > 0 && $0.pid != ownPID && $0.bundle != ownBundle && !$0.bundle.hasPrefix(ownPrefix)
        }
        var privatePackages = Set<String>()
        var publicHosts = Set<String>()
        for app in candidates where !app.bundle.isEmpty {
            if Self.matches(app.bundle, in: protected, prefixes: prefixes) {
                hidden.insert(app.pid)
                if let path = app.package { privatePackages.insert(path) }
            } else if app.isRegular && !Self.systemAgents.contains(app.bundle), let path = app.package {
                publicHosts.insert(path)
            }
        }
        // A running selected package may have several processes with the
        // same package URL. Historical locations apply to nested helpers only.
        let privateHosts = privatePackages.union(knownApps.compactMap {
            protected.contains($0.id) ? $0.url?.standardizedFileURL.path : nil
        })
        for app in candidates {
            if app.package.map(privatePackages.contains) == true || !app.hosts.isDisjoint(with: privateHosts) {
                hidden.insert(app.pid)
            } else if app.isRegular && !app.bundle.isEmpty && !hidden.contains(app.pid)
                        && !Self.systemAgents.contains(app.bundle) && app.hosts.isSubset(of: publicHosts) {
                // Unresolved embedded helpers never join the allow-list.
                visible[app.pid] = app.bundle
            }
        }
    }

    public func admits(_ pid: pid_t, bundle: String) -> Bool {
        !bundle.isEmpty && visible[pid] == BundleID.key(bundle) && !hidden.contains(pid)
    }

    /// A public identity disappearing or being reclassified is not safe to
    /// debounce. Additions alone cannot enter the current allow-list.
    public func revokesAccess(from previous: CapturePolicy) -> Bool {
        previous.visible.contains { visible[$0.key] != $0.value || hidden.contains($0.key) }
    }

    static let systemAgents = BundleID.keys([
        "com.apple.notificationcenterui", "com.apple.dock", "com.apple.systemuiserver",
        "com.apple.controlcenter", "com.apple.WindowManager", "com.apple.loginwindow",
        "com.apple.screencaptureui", "com.apple.ScreenSharingAgent"
    ])
}

public struct WindowRegion: Equatable, Sendable {
    public let pid: pid_t
    public let frame: CGRect
    public let opaque: Bool
    public init(_ pid: pid_t, _ frame: CGRect, opaque: Bool = true) {
        self.pid = pid
        self.frame = frame
        self.opaque = opaque
    }
}

public enum Geometry {
    /// CGWindow and CGDisplay bounds are in global points from the upper
    /// left. Core Image uses pixels with an origin at the lower left.
    public static func regions(frontToBack windows: [WindowRegion], policy: CapturePolicy,
                               display: CGRect, pixels: CGSize) -> [CGRect] {
        guard !policy.hidden.isEmpty, display.isUsable, pixels.width.isFinite, pixels.height.isFinite,
              pixels.width > 0, pixels.height > 0 else { return [] }
        let bounds = CGRect(origin: .zero, size: pixels)
        var front = [CGRect]()
        var result = [CGRect]()
        let sx = pixels.width / display.width, sy = pixels.height / display.height
        for window in windows {
            guard window.frame.isUsable, window.frame.intersects(display) else { continue }
            let rect = window.frame.intersection(display)
            let hidden = policy.hidden.contains(window.pid)
            if hidden {
                var pieces = [rect]
                for cover in front where cover.intersects(rect) {
                    pieces = pieces.flatMap { subtract(cover, from: $0) }
                    if pieces.isEmpty { break }
                    // Bound pathological window stacks. Excess coverage is safe.
                    if pieces.count > 64 { pieces = [rect]; break }
                }
                for piece in pieces {
                    let mask = CGRect(x: (piece.minX - display.minX) * sx,
                                      y: (display.maxY - piece.maxY) * sy,
                                      width: piece.width * sx, height: piece.height * sy)
                    result.append(mask.integral.intersection(bounds))
                }
                if result.count > 128 { return [bounds] }
            }
            if window.opaque && (hidden || policy.visible[window.pid] != nil) {
                front.append(rect)
            }
        }
        return result
    }

    static func subtract(_ cover: CGRect, from r: CGRect) -> [CGRect] {
        let c = r.intersection(cover)
        if c.isNull || c.isEmpty { return [r] }
        return [
            CGRect(x: r.minX, y: r.minY, width: r.width, height: c.minY - r.minY),
            CGRect(x: r.minX, y: c.maxY, width: r.width, height: r.maxY - c.maxY),
            CGRect(x: r.minX, y: c.minY, width: c.minX - r.minX, height: c.height),
            CGRect(x: c.maxX, y: c.minY, width: r.maxX - c.maxX, height: c.height)
        ].filter { !$0.isEmpty }
    }

    public static func resolution(for points: CGSize, scale: CGFloat) -> CGSize {
        guard points.width.isFinite, points.height.isFinite, scale.isFinite,
              points.width > 0, points.height > 0, scale > 0 else { return .zero }
        let ratio = min(scale, 2560 / max(points.width, points.height),
                        sqrt(3_600_000 / (points.width * points.height)))
        func even(_ length: CGFloat) -> CGFloat { max(2, (length * ratio / 2).rounded() * 2) }
        return CGSize(width: even(points.width), height: even(points.height))
    }
}

private extension CGRect {
    var isUsable: Bool {
        !isNull && !isEmpty && !isInfinite && minX.isFinite && minY.isFinite &&
        width.isFinite && height.isFinite
    }
}

/// Every filter change, pause, or stop invalidates the old stream. Frames
/// queued on another thread cannot paint over the new privacy state.
public struct FrameGate: Sendable {
    private var current: UUID?
    public init() {}
    public mutating func open() -> UUID {
        let ticket = UUID()
        current = ticket
        return ticket
    }
    public mutating func close() { current = nil }
    public func accepts(_ ticket: UUID) -> Bool { current == ticket }
}

public enum Destination: Hashable, Sendable {
    case window
    case external(CGDirectDisplayID)

    public func canPresent(from source: CGDirectDisplayID, connected: Set<CGDirectDisplayID>,
                           mirrored: Bool) -> Bool {
        guard !mirrored, connected.contains(source) else { return false }
        switch self {
        case .window: return true
        case .external(let target): return source != target && connected.contains(target)
        }
    }
}
