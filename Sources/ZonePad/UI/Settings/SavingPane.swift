import SwiftUI
import ZonePadCore

/// Whether copies are saved, and which kinds.
struct SavingPane: View {
    let store: ConfigStore
    let history: HistoryController

    private var settings: ClipboardSettings { store.settings.clipboard }

    var body: some View {
        SettingsForm(pane: .saving) {
            Section {
                SettingSwitch(
                    title: Strings.historySave, note: Strings.historySaveNote,
                    isOn: store.binding(\.clipboard.isOn))
                if settings.isOn, settings.isPaused {
                    LabeledContent {
                        Button(Strings.resume) { history.setPaused(false) }
                    } label: {
                        SettingLabel(title: Strings.historyPaused, note: Strings.historyPausedNote)
                    }
                }
            }
            if settings.isOn {
                Section(Strings.historyKinds) {
                    toggle(Strings.historyText, Strings.historyTextNote, \.clipboard.savesText)
                    toggle(Strings.historyImages, Strings.historyImagesNote, \.clipboard.savesImages)
                    toggle(Strings.historyFiles, Strings.historyFilesNote, \.clipboard.savesFiles)
                }
                Section(Strings.picturesSection) {
                    toggle(
                        Strings.screenshotsCopy, Strings.screenshotsCopyNote, \.clipboard.copiesScreenshots)
                    if settings.savesScreenshots, history.model.isScreenshotFolderDenied { denied }
                    toggle(Strings.historyWords, Strings.historyWordsNote, \.clipboard.readsWords)
                }
            }
        }
    }

    private var denied: some View {
        VStack(alignment: .leading, spacing: Theme.Space.small) {
            Notice(text: Strings.screenshotsDenied)
            HStack {
                Button(Strings.openSettings, action: Permission.openFolders)
                Button(Strings.tryAgain, action: history.retryScreenshots)
            }
        }
    }

    private func toggle(
        _ title: String, _ note: String, _ path: WritableKeyPath<AppSettings, Bool> & Sendable
    ) -> some View {
        SettingSwitch(title: title, note: note, isOn: store.binding(path))
    }
}
