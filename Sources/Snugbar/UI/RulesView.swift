import SnugbarCore
import SwiftUI

/// The rules, or what they did.
struct RulesWindow: View {
    enum Tab: CaseIterable { case rules, diary }

    let store: ConfigStore
    let tool: FolderRules
    @State var tab = Tab.rules

    var body: some View {
        VStack(spacing: 0) {
            Segments(title: Strings.rules, values: Tab.allCases, selection: $tab) {
                Text($0 == .rules ? Strings.rulesTab : Strings.diaryTab)
            }
            .padding(.horizontal, Theme.Space.large)
            Form {
                if tab == .rules { RuleSections(store: store, tool: tool) } else { DiarySections(tool: tool) }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
    }
}

/// Folders with their rules. On the settings page and in the window.
struct RuleSections: View {
    private struct Chosen: Identifiable {
        let rule: FileRule
        let folder: String
        var isNew = false
        /// Only the files and one button.
        var onlyPreview = false
        var id: UUID { rule.id }
    }

    let store: ConfigStore
    let tool: FolderRules
    @State private var chosen: Chosen?
    @State private var isRefused = false

    private var folders: [RuleFolder] { store.settings.rules.folders }

    var body: some View {
        ForEach(tool.held.sorted { $0.value.rule < $1.value.rule }, id: \.key) { id, held in
            Section {
                LabeledContent {
                    Button(Strings.ruleAllow) { Task { await tool.allowHeld(id) } }
                    Button(Strings.off) { tool.edit(id) { $0.isOn = false } }
                } label: {
                    SettingLabel(title: Strings.ruleHeld(held), note: Strings.ruleHeldNote)
                }
            }
        }
        ForEach(folders) { folder in
            Section {
                if tool.refused.contains(folder.path) { Notice(text: Strings.rulesFolderClosed) }
                ForEach(folder.rules) { rule in row(rule, folder.path) }
                Menu(Strings.ruleAdd) {
                    Button(Strings.ruleEmpty) {
                        edit(FileRule(name: Strings.ruleNew), folder.path)
                    }
                    Divider()
                    ForEach(Strings.readyMade) { rule in
                        Button(rule.name) {
                            edit(
                                FileRule(name: rule.name, conditions: rule.conditions, actions: rule.actions),
                                folder.path)
                        }
                    }
                }
                .fixedSize()
            } header: {
                HStack {
                    Text((folder.path as NSString).abbreviatingWithTildeInPath)
                    Spacer()
                    Button(Strings.remove) {
                        store.edit { $0.settings.rules.folders.removeAll { $0.path == folder.path } }
                    }
                    .accessibilityLabel(Strings.removeApp(folder.path))
                }
            }
        }
        Section {
            LabeledContent(folders.isEmpty ? Strings.rulesNoFolders : "") {
                Button(Strings.chooseFolder, action: addFolder)
            }
            if isRefused { Notice(text: Strings.rulesFolderRefused) }
        }
        .sheet(item: $chosen) { chosen in
            RuleEditor(
                store: store, tool: tool, folder: chosen.folder, onlyPreview: chosen.onlyPreview,
                rule: chosen.rule, isNew: chosen.isNew)
        }
    }

    private func edit(_ rule: FileRule, _ folder: String) {
        chosen = Chosen(rule: rule, folder: folder, isNew: true)
    }

    private func addFolder() {
        guard let folder = FolderPicker.choose() else { return }
        isRefused = !tool.places.canWatch(folder)
        guard !isRefused, !folders.contains(where: { $0.path == folder }) else { return }
        store.edit { $0.settings.rules.folders.append(RuleFolder(path: folder)) }
    }

    private func row(_ rule: FileRule, _ folder: String) -> some View {
        let problem = tool.places.problem(of: rule, in: folder, all: folders)
        return HStack(spacing: Theme.Space.medium) {
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.name)
                Text(
                    problem.map(Strings.text)
                        ?? rule.actions.map { Strings.title(of: $0.verb) }
                        .joined(separator: ", ")
                )
                .font(.subheadline).foregroundStyle(Theme.Palette.onWindowMuted)
            }
            Spacer(minLength: Theme.Space.small)
            Button(Strings.ruleEdit) { chosen = Chosen(rule: rule, folder: folder) }
            Toggle(
                rule.name,
                isOn: Binding(
                    get: { rule.isOn },
                    set: { isOn in
                        if isOn {
                            // First the files that it would take.
                            chosen = Chosen(rule: rule, folder: folder, onlyPreview: true)
                        } else {
                            tool.edit(rule.id) { $0.isOn = false }
                        }
                    })
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(Theme.Palette.switchOn)
            .disabled(problem != nil && !rule.isOn)
        }
    }
}

/// A rule and the files it takes now. It can only be turned on where those are shown.
struct RuleEditor: View {
    private static let mostShown = 100

    let store: ConfigStore
    let tool: FolderRules
    let folder: String
    let onlyPreview: Bool
    @State var rule: FileRule
    let isNew: Bool
    @State private var found: [String]?
    @State private var shortcuts = ShortcutsCatalog()
    @Environment(\.dismiss) private var dismiss

    private var problem: RulePlaces.Problem? {
        tool.places.problem(of: rule, in: folder, all: store.settings.rules.folders)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if onlyPreview {
                    Section { Text(Strings.turnOn(rule.name)).font(Theme.Typeface.heading) }
                } else {
                    editor
                }
                preview
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            HStack(spacing: Theme.Space.small) {
                if !isNew, !onlyPreview {
                    FilledButton(title: Strings.delete, kind: .plain) {
                        store.edit { settings in
                            for index in settings.settings.rules.folders.indices {
                                settings.settings.rules.folders[index].rules.removeAll { $0.id == rule.id }
                            }
                        }
                        dismiss()
                    }
                }
                Spacer()
                FilledButton(title: Strings.cancel, kind: .plain) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if !onlyPreview {
                    FilledButton(title: Strings.save, kind: .plain) { save(turnsOn: false) }
                }
                let isReady = problem == nil && found != nil
                FilledButton(title: onlyPreview ? Strings.ruleTurnOn : Strings.ruleSaveOn, kind: .primary) {
                    save(turnsOn: true)
                }
                .disabled(!isReady)
                .opacity(isReady ? 1 : 0.5)
            }
            .padding(Theme.Space.large)
        }
        .foregroundStyle(Theme.Palette.onWindow)
        .frame(width: Theme.Size.ruleEditor.width, height: Theme.Size.ruleEditor.height)
        .background(Theme.Palette.window)
        .task(id: rule) {
            found = nil
            guard problem == nil, (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
            let names = await tool.preview(rule, in: folder)
            if !Task.isCancelled { found = names }
        }
        .task(id: rule.actions.contains { $0.verb == .shortcut }) {
            if rule.actions.contains(where: { $0.verb == .shortcut }) { await shortcuts.refresh() }
        }
    }

    private func save(turnsOn: Bool) {
        var rule = rule
        // Changed rules start again only after the user agreed to what they take.
        rule.isOn = false
        rule.name = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if rule.name.isEmpty { rule.name = Strings.ruleNew }
        store.edit { settings in
            guard let place = settings.settings.rules.folders.firstIndex(where: { $0.path == folder }) else {
                return
            }
            if let old = settings.settings.rules.folders[place].rules.firstIndex(where: { $0.id == rule.id })
            {
                settings.settings.rules.folders[place].rules[old] = rule
            } else {
                settings.settings.rules.folders[place].rules.append(rule)
            }
        }
        if turnsOn { tool.turnOn(rule.id, seen: found?.count ?? 0) }
        dismiss()
    }

    @ViewBuilder private var editor: some View {
        Section { TextField(Strings.name, text: $rule.name) }
        Section(Strings.ruleNeeds) {
            Picker(Strings.ruleNeeds, selection: $rule.needsAll) {
                Text(Strings.ruleAll).tag(true)
                Text(Strings.ruleAny).tag(false)
            }
            .labelsHidden()
            ForEach($rule.conditions) { $condition in
                HStack {
                    Picker(Strings.ruleNeeds, selection: $condition.subject) {
                        ForEach(RuleCondition.Subject.allCases, id: \.self) {
                            Text(Strings.title(of: $0)).tag($0)
                        }
                    }
                    .labelsHidden().fixedSize()
                    value(of: $condition)
                    removeButton { rule.conditions.removeAll { $0.id == condition.id } }
                }
            }
            Button(Strings.ruleAddCondition) { rule.conditions.append(RuleCondition(.name)) }
                .disabled(rule.conditions.count >= FileRule.most)
        }
        Section(Strings.ruleThen) {
            ForEach($rule.actions) { $action in
                HStack {
                    Picker(Strings.ruleThen, selection: $action.verb) {
                        ForEach(RuleAction.Verb.allCases, id: \.self) { Text(Strings.title(of: $0)).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                    // What was filled in means something else now.
                    .onChange(of: action.verb) { _, verb in
                        action.value = verb == .rename ? Strings.ruleNamePattern : ""
                        action.title = ""
                    }
                    value(of: $action)
                    removeButton { rule.actions.removeAll { $0.id == action.id } }
                }
            }
            Button(Strings.ruleAddAction) { rule.actions.append(RuleAction(.move)) }
                .disabled(rule.actions.count >= FileRule.most)
        }
    }

    private func removeButton(_ remove: @escaping () -> Void) -> some View {
        Button(Strings.remove, systemImage: "minus.circle", action: remove)
            .labelStyle(.iconOnly).buttonStyle(.borderless)
    }

    @ViewBuilder private func value(of condition: Binding<RuleCondition>) -> some View {
        let current = condition.wrappedValue
        if current.usesText {
            TextField(
                Strings.title(of: current.subject), text: condition.text, prompt: Text(Strings.ruleTextHint)
            ).labelsHidden()
        } else if current.subject == .kind {
            Spacer()
            Picker(Strings.title(of: current.subject), selection: condition.kind) {
                ForEach(FileKind.allCases, id: \.self) { Text(Strings.title(of: $0)).tag($0) }
            }
            .labelsHidden().fixedSize()
        } else {
            Spacer()
            TextField(Strings.title(of: current.subject), value: condition.number, format: .number)
                .labelsHidden().frame(width: Theme.Size.limitField)
            Text(current.usesDays ? Strings.ruleDays : Strings.ruleMegabytes)
        }
    }

    @ViewBuilder private func value(of action: Binding<RuleAction>) -> some View {
        let current = action.wrappedValue
        switch current.verb {
        case .move, .copy:
            Spacer()
            Button(
                current.value.isEmpty
                    ? Strings.chooseFolder : (current.value as NSString).abbreviatingWithTildeInPath
            ) {
                if let folder = FolderPicker.choose() { action.wrappedValue.value = folder }
            }
            .lineLimit(1).truncationMode(.middle)
        case .rename:
            TextField(Strings.title(of: .rename), text: action.value).labelsHidden()
                .help(Strings.ruleNameHint)
        case .tag: TextField(Strings.title(of: RuleAction.Verb.tag), text: action.value).labelsHidden()
        case .shortcut:
            Spacer()
            Menu(current.title.isEmpty ? Strings.ruleChooseShortcut : current.title) {
                if case .loaded(let all) = shortcuts.state {
                    ForEach(all) { shortcut in
                        Button(shortcut.name) {
                            action.wrappedValue.value = shortcut.id
                            action.wrappedValue.title = shortcut.name
                        }
                    }
                }
            }
            .fixedSize()
        case .sortByMonth, .sortByKind, .unpack, .trash, .tell: Spacer()
        }
    }

    private var preview: some View {
        Section {
            if let problem {
                Text(Strings.text(of: problem)).foregroundStyle(Theme.Palette.onWindowMuted)
            } else if let found {
                Text(found.isEmpty ? Strings.ruleNothingNow : Strings.ruleTakes(found.count))
                    .font(Theme.Typeface.label)
                ForEach(found.prefix(Self.mostShown), id: \.self) { name in
                    Text(name).lineLimit(1).truncationMode(.middle)
                }
                if found.count > Self.mostShown { Text(Strings.ruleMore(found.count - Self.mostShown)) }
            } else {
                ProgressView().controlSize(.small)
            }
        }
    }
}

/// What happened to which file, newest first.
struct DiarySections: View {
    private struct Run: Identifiable {
        let id: String
        var entries: [DiaryEntry]
    }

    private static let mostRuns = 100
    private static let mostFiles = 50
    let tool: FolderRules

    private var runs: [Run] {
        tool.diary.reduce(into: []) { runs, entry in
            let id = "\(entry.run)\(entry.rule)"
            if runs.last?.id == id {
                runs[runs.count - 1].entries.append(entry)
            } else {
                runs.append(Run(id: "\(id)", entries: [entry]))
            }
        }
    }

    var body: some View {
        if tool.stayed > 0 { Section { Notice(text: Strings.diaryStayed(tool.stayed)) } }
        if tool.diary.isEmpty {
            Section { Text(Strings.diaryEmpty).foregroundStyle(Theme.Palette.onWindowMuted) }
        }
        ForEach(Array(runs.prefix(Self.mostRuns).enumerated()), id: \.element.entries[0].id) { _, run in
            Section {
                ForEach(run.entries.prefix(Self.mostFiles)) { entry in
                    LabeledContent {
                        if entry.canUndo { undo([entry]) }
                    } label: {
                        SettingLabel(title: entry.file, note: Strings.diaryNote(entry))
                    }
                }
                if run.entries.count > Self.mostFiles {
                    Text(Strings.ruleMore(run.entries.count - Self.mostFiles))
                }
            } header: {
                HStack {
                    let first = run.entries[0]
                    Text("\(first.rule), \(first.date.formatted(date: .abbreviated, time: .shortened))")
                    Spacer()
                    let open = run.entries.filter(\.canUndo)
                    if open.count > 1 { undo(open) }
                }
            }
        }
    }

    private func undo(_ entries: [DiaryEntry]) -> some View {
        Button(entries.count == 1 ? Strings.undo : Strings.undoAll(entries.count)) {
            Task { await tool.undo(Set(entries.map(\.id))) }
        }
        .disabled(tool.isUndoing || tool.isChecking)
    }
}
