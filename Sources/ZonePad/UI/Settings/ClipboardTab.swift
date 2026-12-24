import SwiftUI
import ZonePadCore

struct ClipboardTab: View {
    /// A choice that deletes saved copies, waiting for a yes.
    private enum Question: Equatable {
        case clear(HistoryController.ClearRange, removes: Int)
        case change(ClipboardSettings, removes: Int)
    }

    let store: ConfigStore
    let history: HistoryController
    let setSuspended: @MainActor (Bool) -> Void
    @State private var question: Question?
    @State private var clearFailed = false
    @State private var foundNothing = false
    @State private var isShortcutUnsafe = false
    @State private var isChoosingApp = false
    @State private var otherLimit = ""
    @State private var usedSpace = 0

    private var settings: ClipboardSettings { store.settings.clipboard }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.extraLarge) {
                toggle(Strings.historySave, Strings.historySaveNote, \.isOn)
                choices(
                    Strings.historyReturn, [true, false], \.returnPastes, note: Strings.historyReturnNote
                ) {
                    Text($0 ? Strings.historyReturnPastes : Strings.historyReturnCopies)
                }
                kinds
                choices(Strings.historyKeyTitle, HistoryKey.allCases, \.key, note: Strings.historyKeyNote) {
                    Text($0 == .off ? Strings.off : "\($0.mark) \($0.mark)").accessibilityLabel($0.title)
                }
                shortcut
                clips
                choices(
                    Strings.historyPasting, [false, true], \.pastesPlain, note: Strings.historyPastingNote
                ) {
                    Text($0 ? Strings.historyPastingPlain : Strings.historyPastingFormatted)
                }
                limits
                excludedApps
                clearing
            }
            .padding(Theme.Space.extraLarge)
            .frame(maxWidth: Theme.Size.generalWidth)
            .frame(maxWidth: .infinity)
        }
        .task(id: settings.space) { usedSpace = await history.usedSpace() }
        .sheet(isPresented: $isChoosingApp) {
            AppPicker { app in
                edit { $0.exclude(LinkedApp(bundleID: app.bundleID, name: app.name)) }
            }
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

    private var shortcut: some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            Text(Strings.historyShortcut).font(Theme.Typeface.heading)
            HStack(spacing: Theme.Space.small) {
                ShortcutRecorder(shortcut: settings.shortcut, setSuspended: setSuspended) { recorded in
                    isShortcutUnsafe = !recorded.isSafeEverywhere
                    if !isShortcutUnsafe { edit { $0.shortcut = recorded } }
                }
                .frame(width: Theme.Size.sidebar)
                if settings.shortcut != nil {
                    FilledButton(title: Strings.remove, kind: .plain) { edit { $0.shortcut = nil } }
                }
            }
            if isShortcutUnsafe {
                Notice(text: Strings.historyShortcutUnsafe)
            } else if history.model.isShortcutTaken {
                Notice(text: Strings.historyShortcutTaken)
            }
        }
    }

    private var clips: some View {
        let configuration = store.configuration
        return VStack(alignment: .leading, spacing: Theme.Space.medium) {
            Text(Strings.clipsTitle).font(Theme.Typeface.heading)
            if configuration.layouts.contains(where: \.showsCopies) {
                note(Strings.clipsAdded)
            } else {
                FilledButton(title: Strings.clipsAdd, kind: .primary) {
                    // One swipe away from the first layout.
                    store.edit { $0.add(.clips, after: $0.layouts.first?.id) }
                }
                .disabled(!configuration.canAddLayout)
                .opacity(configuration.canAddLayout ? 1 : 0.4)
                note(configuration.canAddLayout ? Strings.clipsNote : Strings.clipsNoRoom)
            }
        }
    }

    private var kinds: some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            Text(Strings.historyKinds).font(Theme.Typeface.heading)
            toggle(Strings.historyText, Strings.historyTextNote, \.savesText)
            toggle(Strings.historyImages, Strings.historyImagesNote, \.savesImages)
            toggle(Strings.historyFiles, Strings.historyFilesNote, \.savesFiles)
            toggle(Strings.screenshotsCopy, Strings.screenshotsCopyNote, \.copiesScreenshots)
            toggle(Strings.historyWords, Strings.historyWordsNote, \.readsWords)
            if settings.savesScreenshots, history.model.isScreenshotFolderDenied {
                Notice(text: Strings.screenshotsDenied)
                HStack(spacing: Theme.Space.small) {
                    FilledButton(title: Strings.openSettings, kind: .plain, action: Permission.openFolders)
                    FilledButton(title: Strings.tryAgain, kind: .plain, action: history.retryScreenshots)
                }
            }
        }
    }

    @ViewBuilder private var limits: some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            choices(Strings.historyLimit, ClipboardSettings.limits, \.limit) {
                Text($0 == ClipboardSettings.unlimited ? Strings.historyUnlimited : $0.formatted())
            }
            HStack(spacing: Theme.Space.small) {
                TextBox(
                    title: Strings.historyOtherLimit, prompt: Strings.historyOtherLimit, text: $otherLimit
                )
                .frame(width: Theme.Size.sidebar)
                .onSubmit(setOtherLimit)
                FilledButton(title: Strings.set, kind: .plain, action: setOtherLimit)
                    .disabled(otherLimitValue == nil)
                    .opacity(otherLimitValue == nil ? 0.4 : 1)
                if !ClipboardSettings.limits.contains(settings.limit) {
                    Text(Strings.historyLimitNow(settings.limit)).font(Theme.Typeface.label)
                }
            }
        }
        choices(Strings.historyAge, ClipboardSettings.ages, \.maxAge, note: Strings.historyAgeNote) {
            Text(Strings.age($0))
        }
        choices(
            Strings.historySpace, ClipboardSettings.spaces, \.space, note: Strings.historySpaceNote(usedSpace)
        ) {
            Text($0 == ClipboardSettings.unlimited ? Strings.historyUnlimited : Strings.gigabytes($0))
        }
    }

    private var excludedApps: some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            HStack {
                Text(Strings.historyExcluded).font(Theme.Typeface.heading)
                Spacer()
                FilledButton(title: Strings.addApp, kind: .plain) { isChoosingApp = true }
            }
            if !settings.excludedApps.isEmpty {
                AppChips(apps: settings.excludedApps) { app in
                    edit { $0.excludedApps.removeAll { $0.id == app.id } }
                }
            }
            note(Strings.historyExcludedNote)
        }
    }

    private var clearing: some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            toggle(Strings.historyClearsOnQuit, Strings.historyClearsOnQuitNote, \.clearsOnQuit)
            Text(Strings.historyClear).font(Theme.Typeface.heading)
            HStack(spacing: Theme.Space.small) {
                ForEach(HistoryController.ClearRange.allCases, id: \.self) { range in
                    FilledButton(title: Strings.title(of: range), kind: .plain, fillsWidth: true) {
                        ask(range)
                    }
                }
            }
            if foundNothing { note(Strings.historyNothingToClear) }
            if clearFailed { Notice(text: Strings.historyClearFailed) }
        }
    }

    private var otherLimitValue: Int? {
        Int(otherLimit.filter { !$0.isWhitespace }).flatMap {
            (1...ClipboardSettings.largestLimit).contains($0) ? $0 : nil
        }
    }

    private func setOtherLimit() {
        guard let value = otherLimitValue else { return }
        otherLimit = ""
        edit { $0.limit = value }
    }

    // MARK: Changing

    private var questionTitle: String {
        switch question {
        case .change(_, let count), .clear(_, let count): Strings.historyRemove(count)
        case nil: ""
        }
    }

    private func ask(_ range: HistoryController.ClearRange) {
        Task {
            let count = await history.clearedCount(range)
            foundNothing = count == 0
            if count > 0 { question = .clear(range, removes: count) }
        }
    }

    /// Asks first when the change would delete copies.
    private func edit(_ change: (inout ClipboardSettings) -> Void) {
        var next = settings
        change(&next)
        guard ClipLimits(next) != ClipLimits(settings) else {
            return store.edit { $0.settings.clipboard = next }
        }
        Task {
            let count = await history.removedCount(by: next)
            if count > 0 { question = .change(next, removes: count) } else { applyLimits(of: next) }
        }
    }

    /// Only the limits: saving may have been paused from the menu while the question was open.
    private func applyLimits(of next: ClipboardSettings) {
        store.edit {
            $0.settings.clipboard.limit = next.limit
            $0.settings.clipboard.maxAge = next.maxAge
            $0.settings.clipboard.space = next.space
        }
    }

    private func answer(_ question: Question) {
        switch question {
        case .clear(let range, _):
            Task {
                clearFailed = await !history.clear(range)
                usedSpace = await history.usedSpace()
            }
        case .change(let next, _): applyLimits(of: next)
        }
    }

    // MARK: Parts

    private func toggle(
        _ title: String, _ note: String, _ path: WritableKeyPath<ClipboardSettings, Bool> & Sendable
    ) -> some View {
        SwitchRow(
            title: title, note: note,
            isOn: Binding(
                get: { settings[keyPath: path] }, set: { value in edit { $0[keyPath: path] = value } }))
    }

    private func choices<Value: Hashable>(
        _ title: String, _ values: [Value], _ path: WritableKeyPath<ClipboardSettings, Value> & Sendable,
        note: String? = nil, @ViewBuilder label: @escaping (Value) -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            Text(title).font(Theme.Typeface.heading)
            HStack(spacing: Theme.Space.small) {
                ForEach(values, id: \.self) { value in
                    ChoiceButton(isOn: settings[keyPath: path] == value) {
                        edit { $0[keyPath: path] = value }
                    } content: {
                        label(value)
                    }
                }
            }
            if let note { self.note(note) }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Theme.Typeface.note).foregroundStyle(Theme.Palette.onWindowMuted)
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
