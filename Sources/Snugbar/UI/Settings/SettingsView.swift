import SnugbarCore
import SwiftUI

/// The settings window: pages at the left, the chosen page beside them. macOS draws the glass.
struct SettingsView: View {
    struct Actions {
        let setSuspended: @MainActor (Bool) -> Void
        let setPadEnabled: @MainActor (Bool) -> Void
        let allowAccess: @MainActor () -> Void
        let versions: NewVersions
    }

    let model: PadModel
    let history: HistoryController
    let tools: ToolHost
    let place: SettingsPlace
    let actions: Actions
    private var store: ConfigStore { model.store }

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(store: store, place: place)
                .frame(width: Theme.Size.sidebar)
                .frame(maxHeight: .infinity)
                .modifier(Glass(shape: RoundedRectangle(cornerRadius: Theme.Radius.panel)))
                .padding(Theme.Size.panelMargin)
            page
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let problem = store.problem {
                        Notice(text: problem == .notSaved ? Strings.notSaved : Strings.restoredStarter)
                            .padding(Theme.Space.large)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(Theme.Palette.onWindow)
        .background(Theme.Palette.windowTint)
        .background(WindowBlur())
        .frame(minWidth: Theme.Size.settingsMinimum.width, minHeight: Theme.Size.settingsMinimum.height)
    }

    @ViewBuilder private var page: some View {
        switch place.pane {
        case .layouts:
            LayoutsPane(
                store: store, startLayout: model.layout.id, place: place, setSuspended: actions.setSuspended)
        case .pad: PadPane(model: model, setEnabled: actions.setPadEnabled)
        case .gestures: GesturesPane(store: store)
        case .saving: SavingPane(store: store, history: history)
        case .opening:
            OpeningPane(store: store, history: history, place: place, setSuspended: actions.setSuspended)
        case .storage: StoragePane(store: store, history: history)
        case .tools: ToolsPane(model: model, place: place, setPadEnabled: actions.setPadEnabled)
        case .keepAwake: KeepAwakePane(store: store, tools: tools, setSuspended: actions.setSuspended)
        case .micMute: MicMutePane(store: store, tools: tools, setSuspended: actions.setSuspended)
        case .watch: WatchPane(store: store, tools: tools)
        case .mirror: MirrorPane(store: store, tools: tools, setSuspended: actions.setSuspended)
        case .mouse: MousePane(store: store, tools: tools, allowAccess: actions.allowAccess)
        case .keys:
            KeysPane(
                store: store, tools: tools, setSuspended: actions.setSuspended,
                allowAccess: actions.allowAccess)
        case .uninstaller: UninstallerPane(store: store, tools: tools)
        case .cleaner: CleanerPane(store: store, tools: tools)
        case .stats: StatsPane(store: store, tools: tools)
        case .background: BackgroundPane(store: store, tools: tools)
        case .archives: ArchivesPane(store: store, tools: tools)
        case .rules: RulesPane(store: store, tools: tools)
        case .torrents: TorrentsPane(store: store, tools: tools)
        case .notch: NotchPane(store: store, tools: tools)
        case .dock: DockPane(store: store, tools: tools)
        case .general: GeneralPane(store: store, versions: actions.versions, allowAccess: actions.allowAccess)
        }
    }
}

private struct SettingsSidebar: View {
    let store: ConfigStore
    let place: SettingsPlace
    @State private var search = ""

    var body: some View {
        VStack(spacing: Theme.Space.medium) {
            searchField.padding(.horizontal, Theme.Space.medium)
            list
        }
        .padding(.top, Theme.Size.titleBar)
    }

    private var searchField: some View {
        HStack(spacing: Theme.Space.small) {
            Image(systemName: "magnifyingglass").accessibilityHidden(true)
            TextField(
                Strings.search, text: $search,
                prompt: Text(Strings.search).foregroundStyle(Theme.Palette.onWindowMuted)
            )
            .textFieldStyle(.plain)
            .onExitCommand { search = "" }
            if !search.isEmpty {
                Button(Strings.clearSearch, systemImage: "xmark.circle.fill") { search = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
            }
        }
        .font(Theme.Typeface.row)
        .padding(.horizontal, Theme.Space.medium)
        .frame(height: Theme.Size.sidebarRow)
        .background(Theme.Palette.control, in: Capsule())
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.large) {
                if search.trimmingCharacters(in: .whitespaces).isEmpty { pages } else { results }
            }
            .padding(.horizontal, Theme.Space.medium)
            .padding(.vertical, Theme.Space.small)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .focusable()
        .focusEffectDisabled()
        .onMoveCommand(perform: move)
    }

    private var pages: some View {
        ForEach(SettingsPane.Group.allCases, id: \.self) { group in
            VStack(alignment: .leading, spacing: 2) {
                Text(group.title)
                    .font(Theme.Typeface.caption)
                    .foregroundStyle(Theme.Palette.onWindowMuted)
                    .padding(.horizontal, Theme.Space.small)
                    .padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)
                ForEach(group.panes(for: store.settings, showing: place.pane), id: \.self) { pane in
                    SidebarRow(isOn: pane == place.pane) {
                        place.pane = pane
                    } content: {
                        Label {
                            Text(pane.title)
                        } icon: {
                            Image(systemName: pane.symbol).frame(width: Theme.Size.smallIcon)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var results: some View {
        let found = SettingsSearch.results(for: search)
        if found.isEmpty {
            Text(Strings.searchNothing)
                .font(Theme.Typeface.note)
                .foregroundStyle(Theme.Palette.onWindowMuted)
                .padding(.horizontal, Theme.Space.small)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(found, id: \.title) { result in
                    SidebarRow(isOn: false) {
                        place.pane = result.pane
                        if result.pane == .layouts { place.subject = .layout }
                    } content: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(result.title).lineLimit(2)
                            Text(result.pane.title)
                                .font(Theme.Typeface.caption)
                                .foregroundStyle(Theme.Palette.onWindowMuted)
                        }
                        .padding(.vertical, 5)
                    }
                }
            }
        }
    }

    private func move(_ direction: MoveCommandDirection) {
        let panes = SettingsPane.Group.allCases.flatMap {
            $0.panes(for: store.settings, showing: place.pane)
        }
        guard direction == .up || direction == .down, let index = panes.firstIndex(of: place.pane) else {
            return
        }
        let next = index + (direction == .up ? -1 : 1)
        if panes.indices.contains(next) { place.pane = panes[next] }
    }
}

private struct SidebarRow<Content: View>: View {
    let isOn: Bool
    let action: () -> Void
    @ViewBuilder let content: Content
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            content
                .font(isOn ? Theme.Typeface.rowChosen : Theme.Typeface.row)
                .foregroundStyle(isOn ? Theme.Palette.ink : Theme.Palette.onWindow)
                .padding(.horizontal, Theme.Space.small)
                .frame(maxWidth: .infinity, minHeight: Theme.Size.sidebarRow, alignment: .leading)
                .background(
                    isOn ? Theme.Palette.accent : isHovered ? Theme.Palette.glassHover : .clear,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.control)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The title of a page and one line about it.
struct PageHeader: View {
    let pane: SettingsPane

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(pane.title).font(Theme.Typeface.pageTitle).accessibilityAddTraits(.isHeader)
            Text(pane.note).font(Theme.Typeface.row).foregroundStyle(Theme.Palette.onWindowMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The desktop, softly blurred behind the whole window. macOS makes it solid when the user prefers that.
struct WindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
