import SnugbarCore
import SwiftUI

/// How the user reaches the copies, and what choosing one does.
struct OpeningPane: View {
    let store: ConfigStore
    let history: HistoryController
    let place: SettingsPlace
    let setSuspended: @MainActor (Bool) -> Void
    @State private var isShortcutUnsafe = false

    private var settings: ClipboardSettings { store.settings.clipboard }

    var body: some View {
        SettingsForm(pane: .opening) {
            Section {
                SettingChoice(
                    title: Strings.historyKeyTitle, values: HistoryKey.allCases,
                    selection: store.binding(\.clipboard.key)
                ) {
                    Text($0 == .off ? Strings.off : "\($0.mark) \($0.mark)").accessibilityLabel($0.title)
                }
                shortcut
            } header: {
                Text(Strings.openingSection)
            } footer: {
                FormNote(Strings.historyKeyNote)
            }
            Section(Strings.choosingSection) {
                SettingSwitch(
                    title: Strings.historyPreview, note: Strings.historyPreviewNote,
                    isOn: store.binding(\.clipboard.showsPreview))
                SettingChoice(
                    title: Strings.historyReturn, note: Strings.historyReturnNote, values: [true, false],
                    selection: store.binding(\.clipboard.returnPastes)
                ) {
                    Text($0 ? Strings.historyReturnPastes : Strings.historyReturnCopies)
                }
                SettingChoice(
                    title: Strings.historyPasting, note: Strings.historyPastingNote, values: [false, true],
                    selection: store.binding(\.clipboard.pastesPlain)
                ) {
                    Text($0 ? Strings.historyPastingPlain : Strings.historyPastingFormatted)
                }
            }
            Section(Strings.clipsTitle) { clips }
        }
    }

    @ViewBuilder private var shortcut: some View {
        LabeledContent(Strings.historyShortcut) {
            HStack(spacing: Theme.Space.small) {
                ShortcutRecorder(shortcut: settings.shortcut, setSuspended: setSuspended, isSmall: true) {
                    recorded in
                    isShortcutUnsafe = !recorded.isSafeEverywhere
                    if !isShortcutUnsafe { store.edit { $0.settings.clipboard.shortcut = recorded } }
                }
                if settings.shortcut != nil {
                    Button(Strings.remove) { store.edit { $0.settings.clipboard.shortcut = nil } }
                }
            }
        }
        if isShortcutUnsafe {
            Notice(text: Strings.historyShortcutUnsafe)
        } else if history.model.isShortcutTaken {
            Notice(text: Strings.historyShortcutTaken)
        }
    }

    private var clips: some View {
        let configuration = store.configuration
        let existing = configuration.layouts.first(where: \.showsCopies)
        return LabeledContent {
            if let existing {
                Button(Strings.clipsShow) { show(existing.id) }
            } else {
                Button(Strings.clipsAdd) {
                    let layout = PadLayout.clips
                    // One swipe away from the first layout.
                    store.edit { $0.add(layout, after: $0.layouts.first?.id) }
                    show(layout.id)
                }
                .disabled(!configuration.canAddLayout)
            }
        } label: {
            SettingLabel(
                title: Strings.clipsLayoutTitle,
                note: existing != nil
                    ? Strings.clipsAdded
                    : configuration.canAddLayout ? Strings.clipsNote : Strings.clipsNoRoom)
        }
    }

    private func show(_ id: UUID) {
        place.layoutID = id
        place.pane = .layouts
    }
}

extension HistoryKey {
    var mark: String {
        switch self {
        case .command: "⌘"
        case .option: "⌥"
        case .control: "⌃"
        case .off: ""
        }
    }

    fileprivate var title: String {
        switch self {
        case .command: Strings.commandTwice
        case .option: Strings.optionTwice
        case .control: Strings.controlTwice
        case .off: Strings.off
        }
    }
}
