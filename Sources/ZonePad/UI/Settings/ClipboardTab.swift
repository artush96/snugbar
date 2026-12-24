import SwiftUI
import ZonePadCore

struct ClipboardTab: View {
    /// A choice that deletes saved copies, waiting for a yes.
    private enum Question: Equatable {
        case clear
        case lowerLimit(Int, removes: Int)
    }

    let store: ConfigStore
    let history: HistoryController
    @State private var question: Question?
    @State private var clearFailed = false

    private var settings: ClipboardSettings { store.settings.clipboard }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.extraLarge) {
                SwitchRow(
                    title: Strings.historySave, note: Strings.historySaveNote,
                    isOn: Binding(
                        get: { settings.isOn },
                        set: { isOn in store.edit { $0.settings.clipboard.isOn = isOn } }))
                if settings.isOn { screenshots }
                section(Strings.historyKeyTitle, note: Strings.historyKeyNote) {
                    ForEach(HistoryKey.allCases, id: \.self) { key in
                        ChoiceButton(isOn: settings.key == key) {
                            store.edit { $0.settings.clipboard.key = key }
                        } content: {
                            Text(key == .off ? Strings.off : "\(key.mark) \(key.mark)")
                        }
                        .accessibilityLabel(key.title)
                    }
                }
                section(Strings.historyLimit) {
                    ForEach(ClipboardSettings.limits, id: \.self) { limit in
                        ChoiceButton(isOn: settings.limit == limit) {
                            choose(limit)
                        } content: {
                            Text(
                                limit == ClipboardSettings.unlimited
                                    ? Strings.historyUnlimited : limit.formatted())
                        }
                    }
                }
                VStack(alignment: .leading, spacing: Theme.Space.small) {
                    FilledButton(title: Strings.historyClear, kind: .plain) { question = .clear }
                    if clearFailed { Notice(text: Strings.historyClearFailed) }
                }
            }
            .padding(Theme.Space.extraLarge)
            .frame(maxWidth: Theme.Size.generalWidth)
            .frame(maxWidth: .infinity)
        }
        .alert(
            questionTitle, isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }),
            presenting: question
        ) { question in
            Button(Strings.delete, role: .destructive) { answer(question) }
            Button(Strings.cancel, role: .cancel) {}
        } message: { _ in
            Text(Strings.historyClearNote)
        }
    }

    private var screenshots: some View {
        VStack(alignment: .leading, spacing: Theme.Space.small) {
            SwitchRow(
                title: Strings.screenshotsCopy, note: Strings.screenshotsCopyNote,
                isOn: Binding(
                    get: { settings.copiesScreenshots },
                    set: { isOn in store.edit { $0.settings.clipboard.copiesScreenshots = isOn } }))
            if settings.copiesScreenshots, history.model.isScreenshotFolderDenied {
                Notice(text: Strings.screenshotsDenied)
                HStack(spacing: Theme.Space.small) {
                    FilledButton(title: Strings.openSettings, kind: .plain, action: Permission.openFolders)
                    FilledButton(title: Strings.tryAgain, kind: .plain, action: history.retryScreenshots)
                }
            }
        }
    }

    private var questionTitle: String {
        if case .lowerLimit(_, let count) = question { return Strings.historyRemove(count) }
        return Strings.historyClearQuestion
    }

    private func choose(_ limit: Int) {
        Task {
            let count = await history.removedCount(byLimit: limit)
            if count > 0 {
                question = .lowerLimit(limit, removes: count)
            } else {
                store.edit { $0.settings.clipboard.limit = limit }
            }
        }
    }

    private func answer(_ question: Question) {
        switch question {
        case .clear: Task { clearFailed = await !history.clear() }
        case .lowerLimit(let limit, _): store.edit { $0.settings.clipboard.limit = limit }
        }
    }

    private func section(
        _ title: String, note: String? = nil, @ViewBuilder choices: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            Text(title).font(Theme.Typeface.heading)
            HStack(spacing: Theme.Space.small) { choices() }
            if let note {
                Text(note).font(Theme.Typeface.note).foregroundStyle(Theme.Palette.onWindowMuted)
            }
        }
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
