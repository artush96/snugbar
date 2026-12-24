import AppKit
import SwiftUI
import ZonePadCore

/// Name, icon and action of one zone. Recreated for each zone, so its state never leaks to another.
struct ZoneInspector: View {
    enum Kind: CaseIterable { case app, shortcut, media, system, file, link, appleShortcut, layout }

    let store: ConfigStore
    let layoutID: UUID
    let index: Int
    let setSuspended: @MainActor (Bool) -> Void

    /// A kind the user clicked but hasn't completed, such as "Open website" without an address.
    @State private var draft: Kind?
    @State private var isChoosingApp = false
    @State private var isChoosingIcon = false
    @State private var link = ""
    @State private var shortcuts = ShortcutsCatalog()

    private var layouts: [PadLayout] { store.configuration.layouts }
    private var zone: Zone { layouts.first { $0.id == layoutID }?.zones[index] ?? Zone() }
    private var kind: Kind? { draft ?? zone.action.map(Kind.init) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.large) {
                section(Strings.name) {
                    TextBox(title: Strings.name, prompt: zone.automaticTitle(in: layouts), text: name)
                }
                section(Strings.icon) { iconButton }
                section(Strings.action) {
                    LazyVGrid(
                        columns: [GridItem(spacing: Theme.Space.small), GridItem()],
                        spacing: Theme.Space.small
                    ) {
                        ForEach(Kind.allCases, id: \.self) { item in
                            ChoiceButton(isOn: item == kind, fill: Theme.Palette.ink) {
                                draft = item
                            } content: {
                                Text(item.title)
                            }
                        }
                    }
                }
                if let kind { options(for: kind) }
                if zone != Zone() {
                    FilledButton(title: Strings.clearZone, kind: .plain, fillsWidth: true) {
                        draft = nil
                        change { $0 = Zone() }
                    }
                }
            }
            .padding(Theme.Space.large)
        }
        .onAppear { if case .openLink(let url) = zone.action { link = url.absoluteString } }
        .sheet(isPresented: $isChoosingApp) {
            AppPicker { app in set(.openApp(bundleID: app.bundleID, name: app.name)) }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.small) {
            Text(title).font(Theme.Typeface.label)
            content()
        }
    }

    private var iconButton: some View {
        ChoiceButton(isOn: false) {
            isChoosingIcon = true
        } content: {
            HStack(spacing: Theme.Space.medium) {
                ZoneIcon(zone: zone, size: 18)
                Text(zone.symbol == nil ? Strings.automatic : Strings.icon)
            }
        }
        .popover(isPresented: $isChoosingIcon) {
            SymbolPicker(selected: zone.symbol) { symbol in
                change { $0.symbol = symbol }
                isChoosingIcon = false
            }
        }
    }

    @ViewBuilder private func options(for kind: Kind) -> some View {
        switch kind {
        case .app: appOptions
        case .shortcut: shortcutOptions
        case .media:
            list(MediaKey.allCases, id: \.self) { key in
                row(key.title, action: .media(key)) { Image(systemName: key.symbol) }
            }
        case .system:
            list(SystemAction.allCases, id: \.self) { item in
                row(item.title, action: .system(item)) { Image(systemName: item.symbol) }
            }
        case .file: fileOptions
        case .link: linkOptions
        case .appleShortcut: appleShortcutOptions
        case .layout: layoutOptions
        }
    }

    @ViewBuilder private var appOptions: some View {
        if case .openApp(_, let name) = zone.action {
            HStack(spacing: Theme.Space.medium) {
                ZoneIcon(zone: Zone(action: zone.action), size: 24)
                Text(name).font(Theme.Typeface.body)
            }
        }
        let hasApp = if case .openApp = zone.action { true } else { false }
        FilledButton(title: hasApp ? Strings.changeApp : Strings.chooseApp, kind: .primary, fillsWidth: true)
        {
            isChoosingApp = true
        }
    }

    @ViewBuilder private var shortcutOptions: some View {
        let current: Shortcut? = if case .shortcut(let shortcut) = zone.action { shortcut } else { nil }
        ShortcutRecorder(shortcut: current, setSuspended: setSuspended) { set(.shortcut($0)) }
        section(Strings.common) {
            list(ShortcutPreset.allCases, id: \.self) { preset in
                OptionRow(
                    title: preset.title, detail: KeyNames.describe(preset.shortcut),
                    isOn: current == preset.shortcut
                ) {
                    draft = nil
                    change {
                        $0 = Zone(
                            name: preset.title, symbol: preset.symbol, action: .shortcut(preset.shortcut))
                    }
                } icon: {
                    Image(systemName: preset.symbol)
                }
            }
        }
    }

    @ViewBuilder private var fileOptions: some View {
        if case .openFile(let path) = zone.action {
            Text(path).font(Theme.Typeface.note).foregroundStyle(Theme.Palette.onWindowMuted)
        }
        FilledButton(title: Strings.chooseFile, kind: .primary, fillsWidth: true) {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return }
            set(.openFile(path: url.path(percentEncoded: false)))
        }
    }

    @ViewBuilder private var linkOptions: some View {
        TextBox(title: Strings.kindLink, prompt: Strings.linkPlaceholder, text: $link)
            .onChange(of: link) {
                guard let url = WebLink.parse(link) else { return }
                change(group: "link") { $0.action = .openLink(url) }
            }
        if !link.isEmpty, WebLink.parse(link) == nil {
            Text(Strings.linkInvalid).font(Theme.Typeface.note)
        }
    }

    @ViewBuilder private var appleShortcutOptions: some View {
        Group {
            switch shortcuts.state {
            case .loading: Text(Strings.loading)
            case .failed:
                Text(Strings.shortcutsFailed)
                FilledButton(title: Strings.tryAgain, kind: .primary) { Task { await shortcuts.refresh() } }
            case .loaded(let found) where found.isEmpty: Text(Strings.noShortcuts)
            case .loaded(let found):
                list(found, id: \.id) { item in
                    row(item.name, action: .runShortcut(id: item.id, name: item.name)) {
                        Image(systemName: "square.stack.3d.up")
                    }
                }
            }
        }
        .font(Theme.Typeface.body)
        .task { await shortcuts.refresh() }
    }

    @ViewBuilder private var layoutOptions: some View {
        let others = layouts.filter { $0.id != layoutID }
        if others.isEmpty {
            Text(Strings.onlyOneLayout).font(Theme.Typeface.body)
        } else {
            list(others, id: \.id) { item in
                row(item.name, action: .goToLayout(item.id)) { Image(systemName: "rectangle.grid.3x2") }
            }
        }
    }

    private func list<Item, ID: Hashable>(
        _ items: [Item], id: KeyPath<Item, ID>, @ViewBuilder row: @escaping (Item) -> some View
    ) -> some View {
        VStack(spacing: 0) { ForEach(items, id: id) { row($0) } }
            .background(Theme.Palette.field)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control))
    }

    private func row(_ title: String, action: ZoneAction, @ViewBuilder icon: () -> some View) -> some View {
        OptionRow(title: title, isOn: zone.action == action, action: { set(action) }, icon: icon)
    }

    private var name: Binding<String> {
        Binding(
            get: { zone.name ?? "" },
            set: { text in
                let short = String(text.prefix(Zone.maxNameLength))
                change(group: "name") { $0.name = short.isEmpty ? nil : short }
            })
    }

    /// A new action brings its own name and icon.
    private func set(_ action: ZoneAction) {
        draft = nil
        change { $0 = Zone(action: action) }
    }

    private func change(group: String? = nil, _ edit: (inout Zone) -> Void) {
        var next = zone
        edit(&next)
        let changed = next
        store.edit(group: group.map { "\($0)-\(layoutID)-\(index)" }) {
            $0.update(layoutID) { $0.setZone(index, changed) }
        }
    }
}

extension ZoneInspector.Kind {
    init(_ action: ZoneAction) {
        self =
            switch action {
            case .openApp: .app
            case .openFile: .file
            case .openLink: .link
            case .shortcut: .shortcut
            case .media: .media
            case .system: .system
            case .runShortcut: .appleShortcut
            case .goToLayout: .layout
            }
    }

    var title: String {
        switch self {
        case .app: Strings.kindApp
        case .shortcut: Strings.kindShortcut
        case .media: Strings.kindMedia
        case .system: Strings.kindSystem
        case .file: Strings.kindFile
        case .link: Strings.kindLink
        case .appleShortcut: Strings.kindAppleShortcut
        case .layout: Strings.kindLayout
        }
    }
}
