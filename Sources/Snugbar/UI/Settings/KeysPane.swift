import SnugbarCore
import SwiftUI

struct KeysPane: View {
    let store: ConfigStore
    let tools: ToolHost
    let setSuspended: @MainActor (Bool) -> Void
    let allowAccess: @MainActor () -> Void
    @State private var isAsking = false
    @State private var isDeleting = false
    @State private var hasFailedToDelete = false

    private var settings: KeysSettings { store.settings.keys }

    var body: some View {
        SettingsForm(pane: .keys) {
            Section {
                SettingSwitch(
                    title: Strings.keysUse, note: Strings.keysUseNote, isOn: store.binding(\.keys.isOn))
            }
            if settings.isOn, let keys = tools.keys {
                Section(Strings.now) { now(keys) }
                Section(Strings.keysOnScreen) { display(keys) }
                recording(keys)
            }
        }
        .alert(Strings.keysRecordAsk, isPresented: $isAsking) {
            Button(Strings.keysRecordStart) { tools.keys?.startRecording() }
            Button(Strings.cancel, role: .cancel) {}
        } message: {
            Text(settings.recordsAll ? Strings.keysRecordAllNote : Strings.keysRecordNote)
        }
        .alert(Strings.keysDeleteAsk, isPresented: $isDeleting) {
            Button(Strings.delete, role: .destructive) {
                hasFailedToDelete = settings.folder.map { !KeyFile.delete(in: $0) } ?? false
            }
            Button(Strings.cancel, role: .cancel) {}
        } message: {
            Text(Strings.keysDeleteNote)
        }
    }

    @ViewBuilder private func now(_ keys: ShowKeys) -> some View {
        LabeledContent {
            Button(keys.isShowing ? Strings.stop : Strings.start) { keys.toggle() }
        } label: {
            SettingLabel(
                title: keys.isShowing ? Strings.keysShowing : Strings.keysHidden,
                note: keys.end.map(Strings.keysEnd))
        }
        switch keys.problem {
        case .refused:
            LabeledContent(Strings.mouseRefused) {
                Button(Strings.allowAccess + "…", action: allowAccess)
            }
        case .file(let failure): Notice(text: Strings.text(of: failure))
        case .noFolder, nil: EmptyView()
        }
        ShortcutRow(
            title: Strings.keysShortcut, shortcut: store.binding(\.keys.shortcut),
            isTaken: keys.isShortcutTaken, setSuspended: setSuspended)
        SettingChoice(
            title: Strings.keysTurnOff, note: Strings.keysTurnOffNote, values: KeysSettings.limits,
            isMenu: true, selection: store.binding(\.keys.turnsOffAfter)
        ) {
            Text(Strings.afterMinutes($0))
        }
    }

    @ViewBuilder private func display(_ keys: ShowKeys) -> some View {
        SettingSwitch(
            title: Strings.keysAll, note: Strings.keysAllNote, isOn: store.binding(\.keys.showsAll))
        SettingSwitch(title: Strings.keysClicks, isOn: store.binding(\.keys.showsClicks))
        SettingSwitch(
            title: Strings.keysZones, note: Strings.keysZonesNote, isOn: store.binding(\.keys.showsZones))
        SettingChoice(
            title: Strings.keysSpot, values: KeysSettings.Spot.allCases, isMenu: true,
            selection: store.binding(\.keys.spot)
        ) {
            Text(Strings.title(of: $0))
        }
        SettingChoice(
            title: Strings.keysSize, values: KeysSettings.Size.allCases,
            selection: store.binding(\.keys.size)
        ) {
            Text(Strings.title(of: $0))
        }
        SettingChoice(
            title: Strings.keysStay, values: KeysSettings.stays, isMenu: true,
            selection: store.binding(\.keys.staysFor)
        ) {
            Text(Strings.seconds($0))
        }
    }

    private func recording(_ keys: ShowKeys) -> some View {
        Section {
            LabeledContent {
                HStack(spacing: Theme.Space.small) {
                    Button(Strings.chooseFolder) { chooseFolder() }.disabled(keys.isRecording)
                    if keys.isRecording {
                        Button(Strings.keysStopRecording) { keys.stopRecording() }
                    } else {
                        Button(Strings.keysRecordStart + "…") { isAsking = true }
                            .disabled(settings.folder == nil)
                    }
                }
            } label: {
                SettingLabel(
                    title: keys.isRecording ? Strings.keysRecording : Strings.keysNotRecording,
                    note: settings.folder ?? Strings.keysNoFolder)
            }
            SettingSwitch(
                title: Strings.keysRecordAll, note: Strings.keysRecordAllHint,
                isOn: store.binding(\.keys.recordsAll))
            SettingSwitch(
                title: Strings.keysShowWhile, isOn: store.binding(\.keys.showsWhileRecording))
            if let folder = settings.folder, !keys.isRecording {
                LabeledContent(KeyFile.name) {
                    HStack(spacing: Theme.Space.small) {
                        Button(Strings.showInFinder) {
                            NSWorkspace.shared.activateFileViewerSelecting([KeyFile.url(in: folder)])
                        }
                        Button(Strings.delete + "…") { isDeleting = true }
                    }
                }
                if hasFailedToDelete { Notice(text: Strings.keysNotDeleted) }
            }
        } header: {
            Text(Strings.keysRecordTitle)
        } footer: {
            FormNote(Strings.keysFooter)
        }
    }

    private func chooseFolder() {
        guard let folder = FolderPicker.choose() else { return }
        hasFailedToDelete = false
        store.edit { $0.settings.keys.folder = folder }
    }
}

@MainActor
enum FolderPicker {
    /// - Returns: nil when the user cancelled.
    static func choose() -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let path = url.path(percentEncoded: false)
        return Files.realPath(path) ?? path
    }
}
