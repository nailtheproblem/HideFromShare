import SwiftUI
import HideFromShareCore

struct Panel: View {
    @ObservedObject var model: Model
    private var strings: AppStrings { model.strings }
    static let initialSize = CGSize(width: 360, height: 460)
    static let minimumSize = CGSize(width: 344, height: 334)
    @FocusState private var searchFocused: Bool
    @State private var help = false
    @Environment(\.colorScheme) private var appearance
    private var accent: Color { appearance == .dark ? Color(red: 0.35, green: 0.61, blue: 1) : Color(red: 0.12, green: 0.36, blue: 0.95) }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 17).padding(.top, 17).padding(.bottom, 12)
            if help {
                ScrollView {
                    guide.frame(maxWidth: 640, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 18) {
                        description.fixedSize(horizontal: true, vertical: false)
                        Spacer()
                        scopePicker.frame(width: 240)
                    }
                    .frame(minWidth: 600)
                    .padding(.horizontal, 17).padding(.bottom, 9)
                    VStack(spacing: 0) {
                        description.padding(.horizontal, 18).padding(.bottom, 12)
                        scopePicker.padding(.horizontal, 15).padding(.bottom, 3)
                    }
                }
                appList
                Divider().padding(.horizontal, 16)
                controls.frame(maxWidth: 420).padding(15)
            }
        }
        .frame(maxWidth: 1250)
        .frame(minWidth: Self.minimumSize.width, idealWidth: Self.initialSize.width, maxWidth: .infinity,
               minHeight: Self.minimumSize.height, idealHeight: Self.initialSize.height, maxHeight: .infinity,
               alignment: .top)
        .background(appearance == .dark ? Color(white: 0.135) : Color(white: 0.998))
        .tint(accent)
        .onChange(of: model.scope, initial: true) { _, next in searchFocused = next == .all }
        .onExitCommand {
            if help { help = false }
            else if !model.search.isEmpty { model.search = "" }
            else if model.scope == .all { model.chooseScope(.running) }
            else { model.dismissPanel?() }
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(nsImage: Brand.mark).resizable().frame(width: 31, height: 31)
            if model.scope == .all && !help {
                HStack(spacing: 6) {
                    Button { searchFocused = true } label: {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    }.buttonStyle(.plain).keyboardShortcut("f").accessibilityLabel(strings[.search])
                    TextField(strings[.searchThisMac], text: $model.search)
                        .textFieldStyle(.plain).font(.system(size: 14)).focused($searchFocused)
                        .accessibilityLabel(strings[.searchAll])
                    if !model.search.isEmpty {
                        Button { model.search = ""; searchFocused = true } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }.buttonStyle(.plain).accessibilityLabel(strings[.clearSearch])
                    } else if model.scanning {
                        ProgressView().controlSize(.small).accessibilityLabel(strings[.loadingApps])
                    }
                }
                .padding(.horizontal, 9).frame(height: 31)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.055)))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(
                    searchFocused ? accent.opacity(0.65) : Color.primary.opacity(0.08), lineWidth: 1))
            } else {
                Text(help ? strings[.help] : strings[.appsToHide]).font(.system(size: 19, weight: .bold))
                Spacer()
            }
            if help {
                Button(strings[.done]) { help = false }.buttonStyle(.plain).foregroundStyle(accent)
            } else {
                if model.scope == .running {
                    Button { model.chooseScope(.all) } label: { Image(systemName: "magnifyingglass") }
                        .buttonStyle(ToolStyle()).accessibilityLabel(strings[.searchAll]).help(strings[.searchAll])
                        .keyboardShortcut("f", modifiers: .command)
                }
                options
            }
        }.frame(height: 32)
    }

    private var scopePicker: some View {
        Picker(strings[.appList], selection: Binding(get: { model.scope }, set: { model.chooseScope($0) })) {
            Text(strings[.running]).tag(AppScope.running)
            Text(strings[.all]).tag(AppScope.all)
        }
        .pickerStyle(.segmented).labelsHidden().controlSize(.large)
    }

    private var options: some View {
        Menu {
            Button(strings[.addApp]) { model.addApplication() }
            Menu(strings[.sharing]) {
                Text(strings[.allSelections])
                SharingChoices(strings: strings, current: model.sharing.commonScope == model.sharing.defaultScope
                    ? model.sharing.defaultScope : nil) { model.setSharing($0) }
            }
            Divider()
            Picker(strings[.redaction], selection: Binding(get: { model.style }, set: { model.setStyle($0) })) {
                ForEach(Redaction.allCases, id: \.self) { Text(strings.style($0)).tag($0) }
            }.pickerStyle(.inline)
            Divider()
            Toggle(strings[.showCursor], isOn: Binding(get: { model.showCursor }, set: { _ in model.toggleCursor() }))
            if model.displays.count > 1 {
                Picker(strings[.source], selection: Binding(get: { model.sourceID }, set: { model.chooseSource($0) })) {
                    ForEach(model.displays) { display in Text(display.name).tag(display.id) }
                }.disabled(model.hasOutput)
            }
            Divider()
            Picker(strings[.language], selection: Binding(get: { model.language }, set: { model.setLanguage($0) })) {
                ForEach(AppLanguage.allCases, id: \.self) { language in
                    Text(language.label(in: strings)).tag(language)
                }
            }.pickerStyle(.menu)
            Button(strings[.help]) { help = true }
            Button(strings.format(.quitApp, AppBrand.name)) { model.quit() }.keyboardShortcut("q")
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary).frame(width: 25, height: 28).contentShape(Rectangle())
        }
        .menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize()
        .accessibilityLabel(strings[.options]).help(strings[.options])
    }

    private var selectionSummary: String {
        guard !model.sharing.isEmpty else { return strings[.idle] }
        switch model.sharing.commonScope {
        case .both: return strings.selectionSummary(model.sharing.count)
        case .screenSharing: return strings[.screenSummary]
        case .hdmi:
            if model.otherDisplays.isEmpty { return strings[.connectExternal] }
            return model.destination.externalID == nil ? strings[.selectExternal] : strings[.hdmiSummary]
        case nil: return strings[.mixedSummary]
        }
    }

    private var description: some View {
        let copy: String
        if model.mirrored { copy = strings[.mirroring] }
        else {
            switch model.phase {
            case .idle: copy = selectionSummary
            case .permission: copy = strings.format(.permission, AppBrand.name)
            case .preparing: copy = strings[.preparing]
            case .ready:
                switch model.destination {
                case .window: copy = strings.format(.shareOnly, strings.shareWindowTitle)
                case .external: copy = strings.format(.presenting, model.targetName)
                case .both: copy = strings.format(.bothReady, strings.shareWindowTitle)
                }
            case .blackout: copy = model.canStart ? strings[.blocked] : strings[.scopeBlocked]
            case .error(let message): copy = strings[message]
            }
        }
        return Text(copy).font(.system(size: 13)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
    }

    private var appList: some View {
        let rows = model.visibleApps
        return Group {
            if rows.isEmpty {
                VStack(spacing: 11) {
                    if model.scope == .running {
                        Text(strings[.noRunningApps]).foregroundStyle(.secondary)
                        Button(strings[.searchAll]) { model.chooseScope(.all) }
                    } else if model.scanning {
                        Text(strings[.loadingApps]).foregroundStyle(.secondary)
                    } else {
                        Text(model.search.isEmpty ? strings[.noInstalledApps] : strings[.noResults]).foregroundStyle(.secondary)
                        Button(strings[.chooseApp]) { model.addApplication() }
                    }
                }.frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 285), spacing: 12)], spacing: 2) {
                        ForEach(rows) { item in
                            AppRow(item: item, strings: strings, scope: model.sharing.scope(for: item.id),
                                   showRunning: model.scope == .all && item.running, tint: accent,
                                   changeScope: { model.setSharing($0, for: item) }) {
                                model.toggle(item)
                            }
                        }
                    }.padding(.horizontal, 10)
                }
                .scrollBounceBehavior(.basedOnSize)
                .id(model.scope.rawValue + model.search)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.vertical, 7)
    }

    @ViewBuilder private var controls: some View {
        VStack(spacing: 10) {
            if model.mirrored {
                primary(strings[.displaySettings], symbol: "display.2", enabled: true) { model.openDisplays() }
            } else if model.phase == .permission {
                primary(strings[.recordingSettings], symbol: "gearshape", enabled: true) { model.openPrivacy() }
                HStack(spacing: 12) {
                    secondary(strings[.checkAccess], symbol: "arrow.clockwise") { model.start() }
                        .disabled(!model.canStart)
                    Divider().frame(height: 12)
                    if model.hasOutput { stopButton }
                    else { secondary(strings[.back], symbol: "chevron.left") { model.stop() } }
                }
            } else if model.hasOutput {
                if model.phase.canBlock {
                    primary(strings[.hideAll], symbol: "eye.slash.fill", enabled: true,
                            shortcut: model.hasHotKey ? "⌃⌥⌘B" : nil, dark: true) { model.blackout() }
                } else {
                    primary(model.phase == .blackout ? strings[.resume] : strings[.retry],
                            symbol: "arrow.clockwise", enabled: model.canStart) { model.start() }
                }
                HStack(spacing: 12) {
                    if model.hasShareWindow {
                        secondary(strings[.showWindow], symbol: "macwindow") { model.showOutput() }
                        Divider().frame(height: 12)
                    }
                    stopButton
                }
            } else if model.needsExternalSelection && model.otherDisplays.isEmpty {
                primary(strings[.displaySettings], symbol: "display.2", enabled: true) { model.openDisplays() }
            } else {
                if !model.otherDisplays.isEmpty { destinations }
                switch model.destination {
                case .window where !model.needsExternalSelection:
                    primary(strings[.openWindow], symbol: "macwindow.on.rectangle", enabled: model.canStart) { model.start() }
                case .external, .window:
                    primary(strings[.showExternal], symbol: "display", enabled: model.canStart) { model.start() }
                case .both:
                    primary(strings[.startBoth], symbol: "display.2", enabled: model.canStart) { model.start() }
                }
            }
        }
    }

    private var destinations: some View {
        HStack {
            Text(strings[.destination]).font(.system(size: 13)).foregroundStyle(.secondary)
            Spacer()
            Menu {
                outputChoice(.window, strings[.shareWindow])
                ForEach(model.otherDisplays) { display in
                    outputChoice(.external(display.id), display.name)
                }
                Divider()
                ForEach(model.otherDisplays) { display in
                    outputChoice(.both(display.id), strings.format(.bothTarget, display.name))
                }
            } label: { Text(model.targetName).lineLimit(1).truncationMode(.middle) }
                .frame(maxWidth: 222)
                .help(model.targetName)
        }
    }

    private func outputChoice(_ output: OutputSelection, _ title: String) -> some View {
        Button { model.chooseTarget(output) } label: {
            if !model.needsExternalSelection && model.destination == output { Label(title, systemImage: "checkmark") }
            else { Text(title) }
        }
        .disabled(!model.sharing.isEmpty && !model.sharing.covers(output))
    }

    private var stopButton: some View {
        secondary(strings[.stop], symbol: "stop.fill") { model.stop() }
    }

    private func secondary(_ label: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 11))
                Text(label).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
            }.frame(maxWidth: .infinity).frame(height: 22).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func primary(_ label: String, symbol: String, enabled: Bool, shortcut: String? = nil,
                         dark: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                Text(label).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.9)
                if let shortcut { Text(shortcut).font(.system(size: 12)).opacity(0.77).padding(.leading, 4) }
            }.frame(maxWidth: .infinity).frame(height: 41).contentShape(Rectangle())
        }.buttonStyle(ActionStyle(enabled: enabled, dark: dark)).disabled(!enabled)
    }

    private var guide: some View {
        VStack(alignment: .leading, spacing: 18) {
            guideItem("macwindow.on.rectangle", strings[.meetings], strings.format(.meetingHelp, strings.shareWindowTitle))
            guideItem("rectangle.on.rectangle", strings[.sharing], strings[.shareHelp])
            guideItem("display.2", strings[.projectors], strings[.projectorHelp])
            guideItem("eye.slash", strings[.hideAll], strings[.blackoutHelp])
            guideItem("lock", strings[.limits], strings[.limitsHelp])
        }.padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 23)
    }

    private func guideItem(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(width: 21).foregroundStyle(accent)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(detail).font(.system(size: 13)).lineSpacing(3).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

@MainActor
private enum AppIcons {
    static let cache: NSCache<NSURL, NSImage> = {
        let icons = NSCache<NSURL, NSImage>()
        icons.countLimit = 256
        return icons
    }()

    static func icon(for app: AppChoice) -> NSImage {
        guard let url = app.url else { return NSApp.applicationIconImage }
        if let saved = cache.object(forKey: url as NSURL) { return saved }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        cache.setObject(image, forKey: url as NSURL)
        return image
    }
}

private struct SharingChoices: View {
    let strings: AppStrings
    let current: SharingScope?
    let choose: (SharingScope) -> Void

    var body: some View {
        ForEach(SharingScope.allCases, id: \.self) { scope in
            Button { choose(scope) } label: {
                if scope == current { Label(strings.scopeName(scope), systemImage: "checkmark") }
                else { Text(strings.scopeName(scope)) }
            }
        }
    }
}

private struct AppRow: View {
    let item: AppChoice
    let strings: AppStrings
    let scope: SharingScope?
    private var chosen: Bool { scope != nil }
    let showRunning: Bool
    let tint: Color
    let changeScope: (SharingScope) -> Void
    let action: () -> Void
    @State private var hovered = false

    private func scopeLabel(_ scope: SharingScope) -> some View {
        HStack(spacing: 4) {
            Text(strings.scopeName(scope, compact: true)).font(.system(size: 12, weight: .medium))
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
        }
        .foregroundStyle(tint).fixedSize()
        .padding(.horizontal, 3).frame(height: 30).contentShape(Rectangle())
    }

    private var rowLabel: some View {
        HStack(spacing: 9) {
            Image(nsImage: AppIcons.icon(for: item)).resizable().interpolation(.high).frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.name).font(.system(size: 13.5, weight: chosen ? .medium : .regular)).lineLimit(1)
                if showRunning {
                    Text(strings[.running]).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize()
                }
            }
            Spacer(minLength: 6)
            if let scope {
                scopeLabel(scope).hidden()
                Image(systemName: "checkmark.circle.fill").font(.system(size: 18))
                    .symbolRenderingMode(.palette).foregroundStyle(Color.white, tint)
                    .frame(width: 20, height: 20)
            } else {
                Circle().strokeBorder(Color.primary.opacity(hovered ? 0.35 : 0.18), lineWidth: 1.25)
                    .frame(width: 17, height: 17).frame(width: 20, height: 20)
            }
        }
        .padding(.leading, 8).padding(.trailing, 11).frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(chosen ? tint.opacity(hovered ? 0.15 : 0.095) : Color.primary.opacity(hovered ? 0.055 : 0)))
        .contentShape(Rectangle())
    }

    private var stateDescription: String {
        let prefix = showRunning ? strings[.running] + ", " : ""
        guard let scope else { return prefix + strings[.visible] }
        return prefix + strings[.hidden] + ", " + strings.scopeName(scope)
    }

    @ViewBuilder private var sharingMenu: some View {
        if let scope {
            Menu {
                Text(strings[.hideOn])
                SharingChoices(strings: strings, current: scope, choose: changeScope)
            } label: { scopeLabel(scope) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(item.name + ", " + strings[.hideOn])
            .accessibilityValue(strings.scopeName(scope))
            .help(strings[.hideOn] + " · " + strings.scopeName(scope))
            .padding(.trailing, 40)
        }
    }

    var body: some View {
        Button(action: action) { rowLabel }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .accessibilityLabel(item.name)
            .accessibilityValue(stateDescription)
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .help(item.name)
            .overlay(alignment: .trailing) { sharingMenu }
    }
}

private struct ToolStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 15, weight: .medium))
            .frame(width: 26, height: 28).contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.45 : 1)
    }
}

private struct ActionStyle: ButtonStyle {
    let enabled: Bool
    let dark: Bool
    @Environment(\.colorScheme) var scheme
    func makeBody(configuration: Configuration) -> some View {
        let top = dark ? Color(white: 0.23) : Color(red: 0.20, green: 0.46, blue: 1.0)
        let base = dark ? Color(white: 0.105) : Color(red: 0.12, green: 0.34, blue: 0.95)
        let inactive = Color.primary.opacity(scheme == .dark ? 0.12 : 0.065)
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        configuration.label
            .foregroundStyle(enabled ? Color.white : Color.primary.opacity(0.43))
            .background(shape.fill(LinearGradient(colors: enabled ? [top, base] : [inactive, inactive],
                                                  startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(Color.primary.opacity(enabled ? 0.11 : 0.035), lineWidth: 0.6))
            .brightness(configuration.isPressed ? -0.095 : 0)
    }
}
