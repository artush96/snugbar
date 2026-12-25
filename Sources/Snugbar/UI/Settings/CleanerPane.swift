import SnugbarCore
import SwiftUI

struct CleanerPane: View {
    let store: ConfigStore
    let tools: ToolHost

    private var settings: CleanerSettings { store.settings.cleaner }

    var body: some View {
        SettingsForm(pane: .cleaner) {
            Section {
                SettingSwitch(
                    title: Strings.cleanerUse, note: Strings.cleanerUseNote,
                    isOn: store.binding(\.cleaner.isOn))
            }
            if settings.isOn, let cleaner = tools.cleaner {
                CleanerResults(cleaner: cleaner, canLook: !settings.kinds.isEmpty)
                if cleaner.state != .scanning { options }
                RemovedList(removed: cleaner.removed, isWorking: cleaner.isWorking) {
                    await cleaner.putBack($0)
                }
            }
        }
        .onAppear { tools.cleaner?.checkSpace() }
    }

    @ViewBuilder private var options: some View {
        ForEach(CleanKind.Group.allCases, id: \.self) { group in
            Section {
                ForEach(CleanKind.allCases.filter { $0.group == group }, id: \.self) { kind in
                    SettingSwitch(
                        title: Strings.title(of: kind), note: Strings.note(of: kind),
                        isOn: Binding(
                            get: { settings.kinds.contains(kind) },
                            set: { isOn in
                                store.edit {
                                    if isOn {
                                        $0.settings.cleaner.kinds.insert(kind)
                                    } else {
                                        $0.settings.cleaner.kinds.remove(kind)
                                    }
                                }
                            }))
                }
                if group == .developer {
                    folders(
                        Strings.cleanerProjects, \.cleaner.projectFolders, note: Strings.cleanerProjectsNote)
                }
                if group == .ownFiles {
                    SettingChoice(
                        title: Strings.cleanerLarge, values: CleanerSettings.sizes, isMenu: true,
                        selection: store.binding(\.cleaner.largeFrom)
                    ) {
                        Text(Strings.bytes(Int64($0) * 1_000_000))
                    }
                    SettingChoice(
                        title: Strings.cleanerOld, values: CleanerSettings.ages, isMenu: true,
                        selection: store.binding(\.cleaner.oldAfter)
                    ) {
                        Text(Strings.afterDays($0))
                    }
                }
            } header: {
                Text(Strings.lookFor(group))
            } footer: {
                if group == .ownFiles { FormNote(Strings.cleanerOwnNote) }
            }
        }
        Section {
            SettingChoice(
                title: Strings.cleanerRemind, note: Strings.cleanerRemindNote, values: CleanerSettings.limits,
                isMenu: true, selection: store.binding(\.cleaner.remindsBelow)
            ) {
                Text($0 == CleanerSettings.never ? Strings.never : Strings.gigabytes($0))
            }
            folders(Strings.cleanerExcluded, \.cleaner.excluded, note: nil)
        } footer: {
            FormNote(Strings.cleanerFooter)
        }
    }

    @ViewBuilder private func folders(
        _ title: String, _ path: WritableKeyPath<AppSettings, [String]> & Sendable, note: String?
    ) -> some View {
        LabeledContent {
            Button(Strings.chooseFolder) {
                guard let folder = FolderPicker.choose(), !store.settings[keyPath: path].contains(folder)
                else { return }
                store.edit { $0.settings[keyPath: path].append(folder) }
            }
        } label: {
            SettingLabel(title: title, note: note)
        }
        ForEach(store.settings[keyPath: path], id: \.self) { folder in
            LabeledContent((folder as NSString).abbreviatingWithTildeInPath) {
                Button(Strings.remove) {
                    store.edit { $0.settings[keyPath: path].removeAll { $0 == folder } }
                }
                .accessibilityLabel(Strings.removeApp(folder))
            }
        }
    }
}

/// Looking, and what was found. On the settings page and in the window of the tool.
struct CleanerResults: View {
    let cleaner: Cleaner
    let canLook: Bool
    @State private var isAsking = false
    @State private var opened: Set<CleanKind> = []

    /// Enough to choose from, without a page that never ends. The biggest come first.
    private static let shownItems = 60

    var body: some View {
        look
        results
    }

    private var look: some View {
        Section {
            LabeledContent {
                if cleaner.state == .scanning {
                    HStack(spacing: Theme.Space.small) {
                        ProgressView().controlSize(.small)
                        Button(Strings.stop) { cleaner.stopScan() }
                    }
                } else {
                    Button(cleaner.found.isEmpty ? Strings.cleanerScan : Strings.cleanerScanAgain) {
                        Task { await cleaner.scan() }
                    }
                    .disabled(!canLook || cleaner.isWorking)
                }
            } label: {
                SettingLabel(
                    title: cleaner.free.map(Strings.freeSpace) ?? Strings.statDisk,
                    note: cleaner.found.isEmpty
                        ? nil : Strings.cleanerFound(cleaner.found.reduce(0) { $0 + $1.size }))
            }
            if cleaner.state == .failed { Notice(text: Strings.cleanerFailed) }
            if cleaner.state == .finished, cleaner.found.isEmpty, cleaner.outcome == nil {
                Text(Strings.cleanerNothing)
            }
            if let outcome = cleaner.outcome {
                Notice(text: Strings.text(of: outcome))
                if case .moved = outcome {
                    LabeledContent(Strings.cleanerTrashNote) {
                        Button(Strings.openTrash) {
                            NSWorkspace.shared.open(URL.homeDirectory.appending(path: ".Trash"))
                        }
                    }
                }
            }
            if !cleaner.chosen.isEmpty {
                LabeledContent(Strings.chosenFiles(cleaner.chosen.count, cleaner.chosenSize)) {
                    Button(Strings.moveToTrash + "…") { isAsking = true }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.Palette.switchOn)
                        .disabled(cleaner.isWorking || cleaner.state == .scanning)
                }
            }
        }
        .alert(Strings.cleanAsk(cleaner.chosen.count, cleaner.chosenSize), isPresented: $isAsking) {
            Button(Strings.moveToTrash) { Task { await cleaner.removeChosen() } }
            Button(Strings.cancel, role: .cancel) {}
        } message: {
            Text(
                cleaner.found.contains { $0.kind.level == .careful && cleaner.chosen.contains($0.id) }
                    ? Strings.cleanCareful : Strings.cleanNote)
        }
    }

    private var results: some View {
        ForEach(CleanKind.Group.allCases, id: \.self) { group in
            let kinds = CleanKind.allCases.filter { kind in
                kind.group == group && cleaner.found.contains { $0.kind == kind }
            }
            if !kinds.isEmpty {
                Section(Strings.title(of: group)) {
                    ForEach(kinds, id: \.self) { kind in result(kind) }
                }
            }
        }
    }

    @ViewBuilder private func result(_ kind: CleanKind) -> some View {
        let items = cleaner.items(of: kind)
        let ids = items.map(\.id)
        let isOpen = opened.contains(kind)
        FileKindRow(
            kind: kind, count: items.count, size: items.reduce(0) { $0 + $1.size }, isOpen: isOpen,
            isChosen: Binding(
                get: { ids.allSatisfy(cleaner.chosen.contains) }, set: { cleaner.choose(ids, $0) })
        ) {
            if isOpen { opened.remove(kind) } else { opened.insert(kind) }
        }
        .disabled(cleaner.isWorking)
        if isOpen {
            ForEach(items.prefix(Self.shownItems)) { item in
                FileRow(
                    title: title(item), note: note(item), path: item.id, size: item.size,
                    isEnabled: !cleaner.isWorking,
                    isChosen: Binding(
                        get: { cleaner.chosen.contains(item.id) }, set: { cleaner.choose([item.id], $0) })
                )
                .padding(.leading, Theme.Space.large)
            }
            if items.count > Self.shownItems {
                Text(Strings.andMore(items.count - Self.shownItems))
                    .foregroundStyle(Theme.Palette.onWindowMuted)
                    .padding(.leading, Theme.Space.large)
            }
        }
    }

    /// A cache is named by the ID of its app. People know the app's name.
    private func title(_ item: CleanFound) -> String {
        guard item.kind == .appCaches,
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.name),
            let app = InstalledApp(url: url)
        else { return item.name }
        return app.name
    }

    private func note(_ item: CleanFound) -> String {
        if cleaner.isInUse(item) { return Strings.cleanInUse }
        let place = (item.id as NSString).deletingLastPathComponent
        return Strings.changed(item.changed, in: (place as NSString).abbreviatingWithTildeInPath)
    }
}

/// All things of one kind, with one sentence about what deleting them costs.
private struct FileKindRow: View {
    let kind: CleanKind
    let count: Int
    let size: Int64
    let isOpen: Bool
    @Binding var isChosen: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.medium) {
            Toggle(isOn: $isChosen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Strings.title(of: kind))
                    Text(Strings.note(of: kind))
                        .font(.subheadline)
                        .foregroundStyle(Theme.Palette.onWindowMuted)
                }
            }
            .toggleStyle(.checkbox)
            Spacer(minLength: Theme.Space.small)
            Text(Strings.bytes(size)).monospacedDigit()
            Button(action: toggle) {
                HStack(spacing: 4) {
                    Text(count.formatted())
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                }
            }
            .accessibilityLabel(isOpen ? Strings.hideItems(count) : Strings.showItems(count))
        }
    }
}
