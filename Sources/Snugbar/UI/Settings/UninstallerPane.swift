import SnugbarCore
import SwiftUI

struct UninstallerPane: View {
    let store: ConfigStore
    let tools: ToolHost
    @State private var search = ""
    @State private var isAsking = false
    @State private var isChoosingApp = false
    @State private var isTarget = false

    private var settings: UninstallerSettings { store.settings.uninstaller }

    var body: some View {
        SettingsForm(pane: .uninstaller) {
            Section {
                SettingSwitch(
                    title: Strings.uninstallerUse, note: Strings.uninstallerUseNote,
                    isOn: store.binding(\.uninstaller.isOn))
            }
            if settings.isOn, let tool = tools.uninstaller {
                if let outcome = tool.outcome { Section { OutcomeNotice(outcome: outcome) } }
                if let review = tool.review {
                    self.review(review, tool)
                } else if tool.isWorking {
                    Section { ProgressView(Strings.looking).frame(maxWidth: .infinity) }
                } else {
                    Section {
                        LabeledContent {
                            Button(Strings.openWindow) {
                                tool.list = .gone
                                tools.openWindow?(.uninstaller)
                            }
                        } label: {
                            SettingLabel(title: Strings.findOrphans, note: Strings.findOrphansNote)
                        }
                    }
                    appList(tool)
                    options
                }
                RemovedList(removed: tool.removed, isWorking: tool.isWorking) { await tool.putBack($0) }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, let tool = tools.uninstaller, !tool.isWorking else { return false }
            return tool.open(path: url.path(percentEncoded: false))
        } isTargeted: {
            isTarget = $0
        }
        .overlay {
            if isTarget, settings.isOn {
                RoundedRectangle(cornerRadius: Theme.Radius.panel)
                    .strokeBorder(Theme.Palette.emphasis, lineWidth: 3)
                    .padding(Theme.Space.small)
                    .allowsHitTesting(false)
            }
        }
        .onAppear { tools.uninstaller?.look() }
        .onChange(of: settings.isOn) {
            // The tool is created a moment after the switch.
            Task { tools.uninstaller?.look() }
        }
        .sheet(isPresented: $isChoosingApp) {
            AppPicker { app in
                store.edit {
                    $0.settings.uninstaller.exclude(LinkedApp(bundleID: app.bundleID, name: app.name))
                }
            }
        }
    }

    private func appList(_ tool: Uninstaller) -> some View {
        let query = search.trimmingCharacters(in: .whitespaces)
        let apps =
            query.isEmpty ? tool.apps : tool.apps.filter { $0.name.localizedStandardContains(query) }
        return Section {
            TextField(Strings.findApp, text: $search)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(apps, id: \.path) { app in
                        HStack(spacing: Theme.Space.medium) {
                            AppIcon(bundleID: app.bundleID, size: Theme.Size.rowIcon)
                            Text(app.name)
                            Spacer()
                            Button(Strings.lookAtFiles + "…") { tool.open(app) }
                                .accessibilityLabel(Strings.lookAtFiles(of: app.name))
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .frame(height: Theme.Size.toolList)
        } header: {
            Text(Strings.installedApps(tool.apps.count))
        } footer: {
            FormNote(Strings.uninstallerDrop)
        }
    }

    @ViewBuilder private var options: some View {
        Section {
            SettingSwitch(
                title: Strings.uninstallerNotice, note: Strings.uninstallerNoticeNote,
                isOn: store.binding(\.uninstaller.notices))
            LabeledContent(Strings.uninstallerExcluded) {
                Button(Strings.addApp) { isChoosingApp = true }
            }
            if !settings.excludedApps.isEmpty {
                AppChips(apps: settings.excludedApps) { app in
                    store.edit { $0.settings.uninstaller.excludedApps.removeAll { $0.id == app.id } }
                }
            }
        } footer: {
            FormNote(Strings.uninstallerFooter)
        }
    }

    @ViewBuilder private func review(_ review: Uninstaller.Review, _ tool: Uninstaller) -> some View {
        Section {
            HStack(spacing: Theme.Space.medium) {
                AppIcon(bundleID: review.app.bundleID, size: Theme.Size.hitTarget)
                VStack(alignment: .leading, spacing: 2) {
                    Text(review.app.name).font(Theme.Typeface.heading)
                    Text(Strings.chosenFiles(review.chosen.count, review.size))
                        .foregroundStyle(Theme.Palette.onWindowMuted)
                }
                Spacer()
                Button(Strings.cancel) { tool.closeReview() }.disabled(tool.isWorking)
                Button(Strings.moveToTrash + "…") { isAsking = true }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.Palette.switchOn)
                    .disabled(review.chosen.isEmpty || tool.isWorking)
            }
            if review.needsFullAccess { FullAccessNotice() }
            if review.files.isEmpty { Text(Strings.nothingFound) }
        }
        .alert(Strings.removeAsk(review.app.name), isPresented: $isAsking) {
            Button(Strings.moveToTrash) { Task { await tool.removeChosen() } }
            Button(Strings.cancel, role: .cancel) {}
        } message: {
            Text(Strings.removeNote(review.chosen.count))
        }
        ForEach(Leftover.Certainty.allCases, id: \.self) { certainty in
            let files = review.files.filter { $0.certainty == certainty && !$0.isSystem }
            if !files.isEmpty {
                Section {
                    ForEach(files) { row($0, review, tool) }
                } header: {
                    Text(Strings.title(of: certainty))
                } footer: {
                    FormNote(Strings.note(of: certainty))
                }
            }
        }
        let system = review.files.filter(\.isSystem)
        if !system.isEmpty {
            Section {
                ForEach(system) { row($0, review, tool) }
            } header: {
                Text(Strings.systemFiles)
            } footer: {
                FormNote(Strings.systemFilesNote)
            }
        }
    }

    private func row(_ file: LeftoverFile, _ review: Uninstaller.Review, _ tool: Uninstaller) -> some View {
        FileRow(
            title: (file.id as NSString).lastPathComponent, note: Strings.why(file), path: file.id,
            size: file.size, isEnabled: !tool.isWorking,
            isChosen: Binding(
                get: { review.chosen.contains(file.id) }, set: { tool.choose(file.id, $0) }))
    }
}
