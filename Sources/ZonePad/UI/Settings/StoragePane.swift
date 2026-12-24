import SwiftUI
import ZonePadCore

/// How long copies stay, which apps are left out, and deleting them.
struct StoragePane: View {
    /// A choice that deletes saved copies, waiting for a yes.
    private enum Question: Equatable {
        case clear(HistoryController.ClearRange, removes: Int)
        case change(ClipboardSettings, removes: Int)
    }

    private enum LimitChoice: Hashable {
        case number(Int)
        case other
    }

    private struct Usage: Equatable {
        var copies = 0
        var pictures = 0
    }

    let store: ConfigStore
    let history: HistoryController
    @State private var question: Question?
    @State private var clearFailed = false
    @State private var foundNothing = false
    @State private var isChoosingApp = false
    @State private var isTypingLimit = false
    @State private var otherLimit = ""
    @State private var range = HistoryController.ClearRange.unpinned
    @State private var usage = Usage()

    private var settings: ClipboardSettings { store.settings.clipboard }

    var body: some View {
        SettingsForm(pane: .storage) {
            Section { usageRow }
            Section(Strings.limitsSection) { limits }
            Section(Strings.privacySection) {
                excludedApps
                SettingSwitch(
                    title: Strings.historyClearsOnQuit, note: Strings.historyClearsOnQuitNote,
                    isOn: store.binding(\.clipboard.clearsOnQuit))
            }
            Section { clearing }
        }
        .task(id: settings) { await readUsage() }
        .sheet(isPresented: $isChoosingApp) {
            AppPicker { app in
                store.edit {
                    $0.settings.clipboard.exclude(LinkedApp(bundleID: app.bundleID, name: app.name))
                }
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

    // MARK: Parts

    private var usageRow: some View {
        VStack(alignment: .leading, spacing: Theme.Space.small) {
            HStack {
                Text(Strings.historyCount(usage.copies, limit: settings.limit))
                    .font(Theme.Typeface.rowChosen)
                Spacer()
                Text(Strings.historySpaceUsed(usage.pictures)).foregroundStyle(Theme.Palette.onWindowMuted)
            }
            if settings.limit != ClipboardSettings.unlimited {
                ProgressView(
                    value: Double(min(usage.copies, settings.limit)), total: Double(settings.limit)
                )
                .tint(Theme.Palette.emphasis)
                .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder private var limits: some View {
        let isCustom = !ClipboardSettings.limits.contains(settings.limit)
        let numbers = ClipboardSettings.limits + (isCustom ? [settings.limit] : [])
        SettingChoice(
            title: Strings.historyLimit, note: Strings.historyLimitNote,
            values: numbers.map(LimitChoice.number) + [.other], isMenu: true,
            selection: Binding(
                get: { isTypingLimit ? .other : .number(settings.limit) },
                set: { choice in
                    isTypingLimit = choice == .other
                    if case .number(let limit) = choice { change { $0.limit = limit } }
                })
        ) { choice in
            switch choice {
            case .other: Text(Strings.historyOtherLimit)
            case .number(let limit):
                Text(limit == ClipboardSettings.unlimited ? Strings.historyUnlimited : limit.formatted())
            }
        }
        if isTypingLimit {
            LabeledContent(Strings.historyLimitField) {
                HStack(spacing: Theme.Space.small) {
                    TextField(Strings.historyLimitField, text: $otherLimit)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: Theme.Size.limitField)
                        .onSubmit(setOtherLimit)
                    Button(Strings.set, action: setOtherLimit).disabled(otherLimitValue == nil)
                }
            }
        }
        SettingChoice(
            title: Strings.historyAge, note: Strings.historyAgeNote, values: ClipboardSettings.ages,
            isMenu: true, selection: limitBinding(\.maxAge)
        ) {
            Text(Strings.age($0))
        }
        SettingChoice(
            title: Strings.historySpace, note: Strings.historySpaceNote, values: ClipboardSettings.spaces,
            isMenu: true, selection: limitBinding(\.space)
        ) {
            Text($0 == ClipboardSettings.unlimited ? Strings.historyUnlimited : Strings.gigabytes($0))
        }
    }

    @ViewBuilder private var excludedApps: some View {
        LabeledContent {
            Button(Strings.addApp) { isChoosingApp = true }
        } label: {
            SettingLabel(title: Strings.historyExcluded, note: Strings.historyExcludedNote)
        }
        if !settings.excludedApps.isEmpty {
            AppChips(apps: settings.excludedApps) { app in
                store.edit { $0.settings.clipboard.excludedApps.removeAll { $0.id == app.id } }
            }
        }
    }

    @ViewBuilder private var clearing: some View {
        LabeledContent {
            HStack(spacing: Theme.Space.small) {
                Picker(Strings.historyClear, selection: $range) {
                    ForEach(HistoryController.ClearRange.allCases, id: \.self) {
                        Text(Strings.title(of: $0)).tag($0)
                    }
                }
                .labelsHidden()
                .fixedSize()
                Button(Strings.historyClearButton) { ask(range) }
            }
        } label: {
            SettingLabel(
                title: Strings.historyClear,
                note: foundNothing ? Strings.historyNothingToClear : Strings.historyClearAsks)
        }
        if clearFailed { Notice(text: Strings.historyClearFailed) }
    }

    // MARK: Changing

    private var otherLimitValue: Int? {
        Int(otherLimit.filter { !$0.isWhitespace }).flatMap {
            (1...ClipboardSettings.largestLimit).contains($0) ? $0 : nil
        }
    }

    private func setOtherLimit() {
        guard let value = otherLimitValue else { return }
        otherLimit = ""
        isTypingLimit = false
        change { $0.limit = value }
    }

    private func limitBinding(_ path: WritableKeyPath<ClipboardSettings, Int> & Sendable) -> Binding<Int> {
        Binding(get: { settings[keyPath: path] }, set: { value in change { $0[keyPath: path] = value } })
    }

    private func readUsage() async {
        usage = Usage(copies: await history.clearedCount(.unpinned), pictures: await history.usedSpace())
    }

    private var questionTitle: String {
        switch question {
        case .change(_, let count): Strings.historyRemove(count)
        case .clear(_, let count): Strings.historyClearQuestion(count)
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

    /// Asks first when a new limit would delete copies.
    private func change(_ change: (inout ClipboardSettings) -> Void) {
        var next = settings
        change(&next)
        guard ClipLimits(next) != ClipLimits(settings) else { return }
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
                await readUsage()
            }
        case .change(let next, _): applyLimits(of: next)
        }
    }
}
