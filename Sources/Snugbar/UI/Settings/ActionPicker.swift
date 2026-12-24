import AppKit
import SnugbarCore
import SwiftUI

enum ActionKind: CaseIterable {
    case app, shortcut, media, system, file, link, appleShortcut, clipboard, tool, layout, sequence

    /// What one step of several actions can be.
    static let steps = allCases.filter { $0 != .layout && $0 != .sequence }
}

/// Chooses one action: first its kind, then the details.
struct ActionPicker: View {
    let layouts: [PadLayout]
    let layoutID: UUID
    let action: ZoneAction?
    var kinds = ActionKind.allCases
    let setSuspended: @MainActor (Bool) -> Void
    /// A new choice, which brings its own name and icon.
    let set: (Zone) -> Void
    /// A change to the current choice. Changes in a row with the same group undo as one.
    let adjust: (_ action: ZoneAction?, _ group: String?) -> Void

    /// A kind the user clicked but hasn't completed, such as "Open website" without an address.
    @State private var draft: ActionKind?
    @State private var isChoosingApp = false
    @State private var link = ""
    @State private var shortcuts = ShortcutsCatalog()

    private var kind: ActionKind? { draft ?? action.map(ActionKind.init) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.large) {
            InspectorSection(title: Strings.action) {
                Picker(Strings.action, selection: Binding(get: { kind }, set: { draft = $0 })) {
                    if kind == nil { Text(Strings.chooseAction).tag(ActionKind?.none) }
                    ForEach(kinds, id: \.self) { Text($0.title).tag(ActionKind?.some($0)) }
                }
                .labelsHidden()
            }
            if let kind { options(for: kind) }
        }
        .onAppear { if case .openLink(let url) = action { link = url.absoluteString } }
        .sheet(isPresented: $isChoosingApp) {
            AppPicker { app in choose(.openApp(bundleID: app.bundleID, name: app.name)) }
        }
    }

    @ViewBuilder private func options(for kind: ActionKind) -> some View {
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
        case .clipboard:
            row(Strings.openClipboard, action: .openClipboard) { Image(systemName: "list.clipboard") }
                .background(Theme.Palette.field, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            list(Array(ZoneAction.copyNumbers), id: \.self) { number in
                row(Strings.pasteCopy(number), action: .pasteCopy(number)) {
                    Image(systemName: "doc.on.clipboard")
                }
            }
        case .tool:
            list(ToolAction.allCases, id: \.self) { item in
                row(item.title, action: .tool(item)) { Image(systemName: item.symbol) }
            }
            Text(Strings.toolActionNote).font(Theme.Typeface.note).foregroundStyle(
                Theme.Palette.onWindowMuted)
        case .layout: layoutOptions
        case .sequence: sequenceOptions
        }
    }

    @ViewBuilder private var appOptions: some View {
        if case .openApp(_, let name) = action {
            HStack(spacing: Theme.Space.medium) {
                ZoneIcon(zone: Zone(action: action), size: 24)
                Text(name).font(Theme.Typeface.body)
            }
        }
        let hasApp = if case .openApp = action { true } else { false }
        FilledButton(title: hasApp ? Strings.changeApp : Strings.chooseApp, kind: .primary, fillsWidth: true)
        {
            isChoosingApp = true
        }
    }

    @ViewBuilder private var shortcutOptions: some View {
        let current: Shortcut? = if case .shortcut(let shortcut) = action { shortcut } else { nil }
        ShortcutRecorder(shortcut: current, setSuspended: setSuspended) { choose(.shortcut($0)) }
        InspectorSection(title: Strings.common) {
            list(ShortcutPreset.allCases, id: \.self) { preset in
                OptionRow(
                    title: preset.title, detail: KeyNames.describe(preset.shortcut),
                    isOn: current == preset.shortcut
                ) {
                    draft = nil
                    set(
                        Zone(name: preset.title, symbol: preset.symbol, action: .shortcut(preset.shortcut)))
                } icon: {
                    Image(systemName: preset.symbol)
                }
            }
        }
    }

    @ViewBuilder private var fileOptions: some View {
        if case .openFile(let path) = action {
            Text(path).font(Theme.Typeface.note).foregroundStyle(Theme.Palette.onWindowMuted)
        }
        FilledButton(title: Strings.chooseFile, kind: .primary, fillsWidth: true) {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return }
            choose(.openFile(path: url.path(percentEncoded: false)))
        }
    }

    @ViewBuilder private var linkOptions: some View {
        TextBox(title: Strings.kindLink, prompt: Strings.linkPlaceholder, text: $link)
            .onChange(of: link) {
                guard let url = WebLink.parse(link) else { return }
                update(.openLink(url), group: "link")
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
        OptionRow(title: title, isOn: self.action == action, action: { choose(action) }, icon: icon)
    }

    @ViewBuilder private var sequenceOptions: some View {
        let steps: [ZoneAction] = if case .sequence(let steps) = action { steps } else { [] }
        StepsEditor(steps: steps, layouts: layouts, layoutID: layoutID, setSuspended: setSuspended) { steps in
            draft = .sequence
            if steps.isEmpty { adjust(nil, nil) } else { update(.sequence(steps)) }
        }
    }

    private func choose(_ action: ZoneAction) {
        draft = nil
        set(Zone(action: action))
    }

    /// Keeps the name and icon the user gave, unless the kind changes.
    private func update(_ next: ZoneAction, group: String? = nil) {
        if action.map(ActionKind.init) == ActionKind(next) {
            adjust(next, group)
        } else {
            set(Zone(action: next))
        }
    }
}

struct InspectorSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.small) {
            Text(title).font(Theme.Typeface.label)
            content
        }
    }
}

extension ActionKind {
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
            case .openClipboard, .pasteCopy: .clipboard
            case .tool: .tool
            case .sequence: .sequence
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
        case .clipboard: Strings.historyTitle
        case .tool: Strings.toolsPane
        case .sequence: Strings.kindSequence
        }
    }
}
