import AppKit
import ScreenCaptureKit
import HideFromShareCore
import UniformTypeIdentifiers

enum Phase: Equatable {
    case idle, permission, preparing, ready, blackout, error(AppStrings.Key)
    var canBlock: Bool { self == .preparing || self == .ready }
}

@MainActor
final class Model: NSObject, ObservableObject {
    @Published private(set) var language: AppLanguage
    private(set) var strings: AppStrings
    @Published private(set) var apps: [AppChoice] = []
    @Published private(set) var sharing: SharingRules
    var selected: Set<String> { sharing.selected }
    @Published private(set) var style: Redaction
    @Published private(set) var showCursor: Bool
    @Published private(set) var displays: [DisplayChoice] = []
    @Published private(set) var sourceID: CGDirectDisplayID = 0
    @Published private(set) var destination: OutputSelection = .window
    @Published private(set) var mirrored = false
    @Published private(set) var phase: Phase = .idle { didSet { phaseChanged?(phase) } }
    @Published private(set) var hasOutput = false
    @Published private(set) var hasHotKey = false
    @Published var search = ""
    @Published private(set) var scope: AppScope = .running
    @Published private(set) var scanning = false

    var languageChanged: (() -> Void)?
    var phaseChanged: ((Phase) -> Void)?
    var showPanel: (() -> Void)?
    var dismissPanel: (() -> Void)?

    private let defaults: UserDefaults
    private let runningApplications: () -> [NSRunningApplication]
    private let scanApps: @Sendable () -> [AppChoice]
    private var installed = [AppChoice]()
    private var added = [String: AppChoice]()
    private var catalogTask: Task<Void, Never>?
    private var outputs = [Destination: OutputWindow]()
    private let key = BlackoutKey()
    private struct ActiveFeed: Equatable {
        let destinations: [Destination]
        let policy: CapturePolicy
    }
    private var feeds = [ActiveFeed]()
    private var captures = [Capture]()
    private var firstFrames = [Int: FilteredFrame]()
    private var gate = FrameGate()
    private var startup: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var pendingReload: Task<Void, Never>?
    private var observers = [(NotificationCenter, NSObjectProtocol)]()
    private static let bundle = BundleID.key(Bundle.main.bundleIdentifier ?? AppBrand.bundleID)
    private static let ownPID = ProcessInfo.processInfo.processIdentifier

    init(defaults: UserDefaults = .standard, runningApplications: @escaping () -> [NSRunningApplication] = {
        NSWorkspace.shared.runningApplications
    }, scanApps: (@Sendable () -> [AppChoice])? = nil) {
        let ownID = Self.bundle
        self.scanApps = scanApps ?? { AppCatalog.scan(excluding: ownID) }
        self.runningApplications = runningApplications
        self.defaults = defaults
        let preference = AppLanguage(rawValue: defaults.string(forKey: "interfaceLanguage") ?? "") ?? .system
        language = preference
        strings = AppStrings(preference)
        sharing = SharingRules(
            selected: Set(defaults.stringArray(forKey: "protectedBundles") ?? []),
            savedScopes: defaults.dictionary(forKey: "sharingByApp") as? [String: String] ?? [:],
            defaultScope: SharingScope(rawValue: defaults.string(forKey: "sharingDefault") ?? "") ?? .both
        )
        style = Redaction(rawValue: defaults.string(forKey: "style") ?? "") ?? .black
        showCursor = defaults.bool(forKey: "cursor")
        super.init()
        key.action = { [weak self] in self?.blackout() }
        refreshDisplays()
        refreshApps()
    }

    var source: DisplayChoice? { displays.first { $0.id == sourceID } }
    var otherDisplays: [DisplayChoice] { displays.filter { $0.id != sourceID } }
    var needsExternalSelection: Bool {
        destination.externalID == nil && !sharing.isEmpty && sharing.commonScope == .hdmi
    }
    var targetName: String {
        if needsExternalSelection { return strings[.chooseDisplay] }
        guard let id = destination.externalID else { return strings[.shareWindow] }
        let name = displays.first(where: { $0.id == id })?.name ?? strings[.external]
        return destination.includesWindow ? strings.format(.bothTarget, name) : name
    }
    var hasShareWindow: Bool { outputs[.window]?.window != nil }
    var activeExternalID: CGDirectDisplayID? {
        guard let id = destination.externalID, outputs[.external(id)]?.window != nil else { return nil }
        return id
    }
    var canStart: Bool {
        guard let source, source.bounds.width.isFinite, source.bounds.height.isFinite,
              !source.bounds.isEmpty, !mirrored, sharing.covers(destination) else { return false }
        return destination.canPresent(from: sourceID, connected: Set(displays.map(\.id)), mirrored: mirrored)
    }

    var visibleApps: [AppChoice] {
        if scope == .running { return apps.filter(\.running) }
        return AppChoice.matching(search, in: apps)
    }

    func chooseScope(_ next: AppScope) {
        guard scope != next else { return }
        search = ""
        scope = next
        if next == .all {
            refreshApps()
            loadCatalog()
        }
    }

    private func loadCatalog() {
        guard catalogTask == nil else { return }
        scanning = true
        let scan = scanApps
        catalogTask = Task { [weak self] in
            let entries = await Task.detached(priority: .userInitiated) { scan() }.value
            guard let self else { return }
            self.installed = entries
            self.refreshApps()
            if self.phase.canBlock { self.validatePolicy() }
            self.scanning = false
            self.catalogTask = nil
        }
    }

    func observe() {
        guard observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            listen(workspace, name) { [weak self] in self?.applicationsChanged() }
        }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            listen(workspace, name) { [weak self] in self?.blackout() }
        }
        listen(.default, NSApplication.didChangeScreenParametersNotification) { [weak self] in
            self?.refreshDisplays()
        }
    }

    private func listen(_ center: NotificationCenter, _ name: NSNotification.Name,
                        perform action: @escaping @MainActor @Sendable () -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { action() }
        }
        observers.append((center, token))
    }

    func preparePanel() {
        search = ""
        scope = .running
        refreshApps()
        refreshDisplays()
    }

    private func refreshApps() {
        let known = Set(installed.map(\.id)).union(added.keys).union(selected)
        let roots = AppCatalog.applicationFolders.map { $0.path + "/" }
        let running = runningApplications().compactMap { app -> AppChoice? in
            guard !app.isTerminated, app.processIdentifier != Self.ownPID,
                  let bundle = app.bundleIdentifier, !bundle.isEmpty else { return nil }
            let id = BundleID.key(bundle)
            guard id != Self.bundle else { return nil }
            // Include standalone menu-bar apps, but not the helper processes
            // inside other applications or system frameworks.
            if app.activationPolicy != .regular {
                guard app.activationPolicy == .accessory, let path = app.bundleURL?.path,
                      !path.lowercased().contains(".app/"),
                      known.contains(id) || roots.contains(where: { path.hasPrefix($0) }) else { return nil }
            }
            return AppChoice(id: id, name: app.localizedName ?? bundle, url: app.bundleURL, running: true)
        }
        var catalog = installed + Array(added.values)
        let present = Set(catalog.map(\.id)).union(running.map(\.id))
        for id in selected.subtracting(present) {
            // A selected app may have moved or been uninstalled. Keep the
            // saved rule reachable in All so it can always be removed.
            // Keep the last observed location for helpers that outlive a
            // selected app, even if Launch Services has no current entry.
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                ?? apps.first(where: { $0.id == id })?.url
            let name = url?.deletingPathExtension().lastPathComponent ?? id
            catalog.append(AppChoice(id: id, name: name, url: url))
        }
        apps = AppChoice.combine(installed: catalog, running: running, selected: selected)
    }

    private func makeFeeds() -> [ActiveFeed] {
        let routes = sharing.feeds(for: destination)
        guard !routes.isEmpty else { return [] }
        let identities = runningApplications().compactMap { app -> AppIdentity? in
            guard !app.isTerminated else { return nil }
            return AppIdentity(app.processIdentifier, app.bundleIdentifier ?? "", regular: app.activationPolicy == .regular,
                               bundleURL: app.bundleURL, executableURL: app.executableURL)
        }
        let known = apps + added.values
        let plans = routes.map { route in
            let policy = CapturePolicy(processes: identities, protected: route.protected,
                                       ownPID: Self.ownPID, ownBundle: Self.bundle, knownApps: known)
            return ActiveFeed(destinations: route.destinations, policy: policy)
        }
        // A rule for an app that has not launched may differ even though
        // both allow-lists and all mask owners are identical. Launch and
        // termination notifications re-evaluate the original rules.
        if plans.count == 2, plans[0].policy == plans[1].policy {
            return [ActiveFeed(destinations: destination.destinations, policy: plans[0].policy)]
        }
        return plans
    }

    private func revokesAccess() -> Bool {
        let next = makeFeeds()
        guard next.count == feeds.count else { return true }
        return zip(next, feeds).contains { new, old in
            new.destinations != old.destinations || new.policy.revokesAccess(from: old.policy)
        }
    }

    private func applicationsChanged() {
        // Revoke the old ticket and clear the surface before yielding to any
        // queued frames. Catalog refreshes and harmless additions can wait.
        if phase.canBlock, !captures.isEmpty, revokesAccess() {
            clearStream()
            phase = .preparing
        }
        // Coalesce a burst without allowing later notifications to postpone
        // a revoked stream's replacement indefinitely.
        guard pendingReload == nil else { return }
        pendingReload = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard let self else { return }
            self.pendingReload = nil
            self.refreshApps()
            if self.phase.canBlock { self.validatePolicy() }
        }
    }

    // Both app enumeration and stream startup can suspend before the first
    // frame. If identities changed in either gap, discard that generation.
    @discardableResult
    private func validatePolicy() -> Bool {
        let latest = makeFeeds()
        guard latest != feeds else { return true }
        rebuild(using: latest)
        return false
    }

    private func refreshDisplays() {
        let next = NSScreen.screens.map(DisplayChoice.init)
        let hasMirror = next.contains { CGDisplayIsInMirrorSet($0.id) != 0 }
        guard next != displays || hasMirror != mirrored else { return }
        // Keep the target black through a resolution/arrangement change.
        // An unplugged target can migrate over the control screen. Only
        // keep the cover if both independent displays are still present.
        let stillIndependent = destination.canPresent(from: sourceID, connected: Set(next.map(\.id)),
                                                       mirrored: hasMirror)
        if hasOutput {
            if stillIndependent {
                blackout()
                if let id = destination.externalID { outputs[.external(id)]?.refitExternal() }
            } else {
                stop()
            }
        }
        displays = next
        mirrored = hasMirror
        if !next.contains(where: { $0.id == sourceID }) {
            sourceID = next.first(where: { CGDisplayIsBuiltin($0.id) != 0 })?.id ?? next.first?.id ?? 0
        }
        if !destination.canPresent(from: sourceID, connected: Set(next.map(\.id)), mirrored: hasMirror) {
            destination = .window
        }
        matchOutputToRules()
    }

    func chooseSource(_ id: CGDirectDisplayID) {
        guard !hasOutput, displays.contains(where: { $0.id == id }) else { return }
        sourceID = id
        if destination.externalID == id { destination = .window }
        matchOutputToRules()
    }

    func chooseTarget(_ target: OutputSelection) {
        guard !hasOutput, sharing.isEmpty || sharing.covers(target),
              target.canPresent(from: sourceID, connected: Set(displays.map(\.id)), mirrored: mirrored) else { return }
        destination = target
    }

    func toggle(_ app: AppChoice) {
        if let current = sharing.scope(for: app.id) {
            // Removing even one rule can reveal a running window. Invalidate
            // queued frames before changing the saved selection.
            if phase.canBlock && destination.destinations.contains(where: current.covers) { blackout() }
            sharing.remove(app.id)
        } else {
            sharing.select(app.id)
        }
        selectionChanged()
    }

    func setSharing(_ scope: SharingScope, for app: AppChoice? = nil) {
        var next = sharing
        if let app { next.set(scope, for: app.id) } else { next.applyToAll(scope) }
        guard next != sharing else { return }
        // A new scope can make a previously hidden app visible. Keep every
        // output black until the presenter explicitly resumes.
        if phase.canBlock { blackout() }
        sharing = next
        selectionChanged()
    }

    private func matchOutputToRules() {
        if !hasOutput, phase == .permission, !canStart { phase = .idle }
        guard !hasOutput, !mirrored, !sharing.isEmpty, !sharing.covers(destination) else { return }
        if sharing.commonScope == .screenSharing {
            destination = .window
        } else if sharing.commonScope == .hdmi {
            // Never pick an arbitrary projector when more than one is attached.
            if let id = destination.externalID ?? (otherDisplays.count == 1 ? otherDisplays.first?.id : nil) {
                destination = .external(id)
            }
        }
    }

    private func selectionChanged() {
        // Use normalized keys for comparisons without rewriting the spelling
        // of an existing rule when a different app is toggled.
        var original = [String: String]()
        for value in defaults.stringArray(forKey: "protectedBundles") ?? [] {
            original[BundleID.key(value)] = value
        }
        defaults.set(sharing.savedScopes, forKey: "sharingByApp")
        defaults.set(sharing.defaultScope.rawValue, forKey: "sharingDefault")
        defaults.set(selected.sorted().map { original[$0] ?? $0 }, forKey: "protectedBundles")
        matchOutputToRules()
        if phase.canBlock {
            if canStart { validatePolicy() } else { blackout() }
        }
    }

    func addApplication() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.applicationBundle]
        picker.allowsMultipleSelection = true
        picker.canChooseDirectories = false
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        picker.prompt = strings[.addToHidden]
        var addedApp = false
        if picker.runModal() == .OK {
            for url in picker.urls {
                if let app = AppCatalog.readApp(at: url), app.id != Self.bundle {
                    added[app.id] = app
                    sharing.select(app.id)
                    addedApp = true
                }
            }
            if addedApp {
                selectionChanged()
                search = ""
                refreshApps()
                chooseScope(.all)
            }
        }
    }

    func setLanguage(_ preference: AppLanguage) {
        guard preference != language else { return }
        strings = AppStrings(preference)
        language = preference
        defaults.set(preference.rawValue, forKey: "interfaceLanguage")
        for output in outputs.values { output.updateLanguage(strings) }
        languageChanged?()
    }

    func setStyle(_ value: Redaction) {
        guard value != style else { return }
        style = value
        defaults.set(value.rawValue, forKey: "style")
        if phase.canBlock { rebuild() }
    }

    func toggleCursor() {
        showCursor.toggle()
        defaults.set(showCursor, forKey: "cursor")
        if phase.canBlock { rebuild() }
    }

    func start() {
        guard !phase.canBlock else { return }
        let requested = destination
        let requestedSource = sourceID
        refreshDisplays()
        guard requested == destination, requestedSource == sourceID, canStart else { return }
        if !CGPreflightScreenCaptureAccess() {
            // A system permission prompt can run a nested event loop. An
            // approval must not start a different screen or selection.
            let requestedRules = sharing
            let requestedDisplays = displays
            let requestedPhase = phase
            let granted = CGRequestScreenCaptureAccess()
            refreshDisplays()
            guard requested == destination, requestedSource == sourceID, requestedRules == sharing,
                  requestedDisplays == displays, requestedPhase == phase, canStart else { return }
            guard granted else {
                phase = .permission
                showPanel?()
                return
            }
        }
        rebuild()
    }

    private func clearStream() {
        gate.close()
        for output in outputs.values { output.render(nil) }
        firstFrames.removeAll()
        startup?.cancel()
        startup = nil
        watchdog?.cancel()
        watchdog = nil
        for capture in captures { capture.stop() }
        captures.removeAll()
        feeds.removeAll()
    }

    private func outputClosed(_ target: Destination) {
        outputs.removeValue(forKey: target)
        if target == .window, !outputs.isEmpty {
            // Closing the meeting window must not uncover the desktop on HDMI.
            clearStream()
            phase = .blackout
            showPanel?()
        } else {
            stop()
        }
    }

    // Transfer each fresh Objective-C snapshot once. Only the main actor
    // reads it while configuring the streams for this generation.
    nonisolated private static func shareableContent() async throws -> sending SCShareableContent {
        try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
    }

    private func rebuild(using initialFeeds: [ActiveFeed]? = nil) {
        clearStream()
        guard let source, canStart else {
            fail(.checkTarget)
            return
        }
        for target in destination.destinations {
            let output = outputs[target] ?? OutputWindow(strings: strings)
            output.didClose = { [weak self] in self?.outputClosed(target) }
            guard output.open(source: source, target: target) else {
                fail(.checkTarget)
                return
            }
            outputs[target] = output
            hasOutput = true
        }
        hasHotKey = key.register()
        phase = .preparing
        let ticket = gate.open()
        let plan = initialFeeds ?? makeFeeds()
        feeds = plan
        startup = Task { [weak self] in
            do {
                let content = try await Self.shareableContent()
                for (index, feed) in plan.enumerated() {
                    guard let self, self.gate.accepts(ticket), !Task.isCancelled, self.validatePolicy() else { return }
                    let stream = Capture(policy: feed.policy, style: self.style, bounds: source.bounds,
                                         showCursor: self.showCursor) { [weak self] update in
                        DispatchQueue.main.async { [weak self] in self?.receive(update, feed: index, ticket: ticket) }
                    }
                    self.captures.append(stream)
                    try await stream.start(display: source.id, content: content)
                }
            } catch {
                guard let self, self.gate.accepts(ticket), !Task.isCancelled else { return }
                if !CGPreflightScreenCaptureAccess() {
                    self.clearStream()
                    self.phase = .permission
                    self.showPanel?()
                } else if case CaptureProblem.missingDisplay = error {
                    self.fail(.noDisplay)
                } else if case CaptureProblem.noPublicApps = error {
                    self.fail(.noPublicApps)
                } else {
                    self.fail(.captureFailed)
                }
            }
        }
        watchdog = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(9)) } catch { return }
            guard let self, self.gate.accepts(ticket), self.phase == .preparing else { return }
            self.fail(.timeout)
        }
    }

    private func render(_ frame: FilteredFrame, feed: Int) {
        for target in feeds[feed].destinations { outputs[target]?.render(frame) }
    }

    private func receive(_ update: CaptureUpdate, feed: Int, ticket: UUID) {
        guard gate.accepts(ticket), feeds.indices.contains(feed) else { return }
        switch update {
        case .frame(let frame):
            if phase == .preparing {
                // Keep every surface black until all filters are ready. If
                // identities changed during startup, discard the entire batch.
                firstFrames[feed] = frame
                guard firstFrames.count == feeds.count, validatePolicy() else { return }
                for (index, first) in firstFrames { render(first, feed: index) }
                firstFrames.removeAll()
                watchdog?.cancel()
                watchdog = nil
                phase = .ready
            } else if phase == .ready {
                render(frame, feed: feed)
            }
        case .blank:
            if phase == .ready { blackout() } else { firstFrames.removeAll() }
        case .interrupted:
            fail(.interrupted)
        }
    }

    private func fail(_ message: AppStrings.Key) {
        clearStream()
        phase = .error(message)
        showPanel?()
    }

    func blackout() {
        guard phase.canBlock else { return }
        clearStream()
        phase = .blackout
    }

    func stop() {
        clearStream()
        key.unregister()
        hasHotKey = false
        for output in outputs.values { output.close() }
        outputs.removeAll()
        hasOutput = false
        matchOutputToRules()
        phase = .idle
    }

    func showOutput() { outputs[.window]?.bringForward() }
    func openPrivacy() { openPreference("com.apple.preference.security?Privacy_ScreenCapture") }
    func openDisplays() { openPreference("com.apple.Displays-Settings.extension") }

    private func openPreference(_ path: String) {
        if let url = URL(string: "x-apple.systempreferences:" + path) { NSWorkspace.shared.open(url) }
    }

    func quit() {
        // AppController stops capture for every termination path.
        NSApp.terminate(nil)
    }
}

#if DEBUG
extension Model {
    func configureSnapshot(_ stage: String) {
        displays = [DisplayChoice(id: 1, name: "Studio Display", bounds: CGRect(x: 0, y: 0, width: 1440, height: 900))]
        sourceID = 1
        mirrored = false
        let files = ["Messages", "Notes", "Mail", "Calendar", "Maps", "Photos", "Passwords", "Preview"]
        let labels: [String]
        switch strings.language {
        case .korean: labels = ["메시지", "메모", "Mail", "캘린더", "지도", "사진", "암호", "미리보기"]
        case .japanese: labels = ["メッセージ", "メモ", "メール", "カレンダー", "マップ", "写真", "パスワード", "プレビュー"]
        case .simplifiedChinese: labels = ["信息", "备忘录", "邮件", "日历", "地图", "照片", "密码", "预览"]
        case .traditionalChinese: labels = ["訊息", "備忘錄", "郵件", "行事曆", "地圖", "照片", "密碼", "預覽程式"]
        default: labels = files
        }
        let all = ["all", "search", "all-dark", "wide-all", "sharing-all"].contains(stage)
        apps = zip(labels, files).map { label, file in
            AppChoice(id: file, name: label, url: URL(fileURLWithPath: "/System/Applications/" + file + ".app"),
                      running: !all || ["Messages", "Maps", "Photos"].contains(file))
        }
        sharing = SharingRules(selected: stage == "start" ? [] : ["Messages", "Mail"])
        if stage == "external" || stage.hasPrefix("sharing") {
            displays.append(DisplayChoice(id: 900, name: "HDMI Projector", bounds: CGRect(x: 1920, y: 0, width: 1920, height: 1080)))
            destination = .external(900)
        }
        if stage.hasPrefix("sharing") {
            sharing.set(.screenSharing, for: "Messages")
            sharing.set(.hdmi, for: "Mail")
            destination = .both(900)
            if stage == "sharing-multiple" {
                displays.append(DisplayChoice(id: 901, name: "Conference Display",
                    bounds: CGRect(x: 3840, y: 0, width: 1920, height: 1080)))
                sharing.applyToAll(.hdmi)
                destination = .window
            }
        }
        if stage == "permission" { phase = .permission }
        if stage == "running" || stage == "blackout" {
            hasOutput = true
            hasHotKey = true
            phase = stage == "running" ? .ready : .blackout
        }
        if all { scope = .all }
        if stage == "search" { search = String(labels[0].prefix(1)) }
    }
}
#endif
