import SnugbarCore
import SwiftUI

struct MicMutePane: View {
    let store: ConfigStore
    let tools: ToolHost
    let setSuspended: @MainActor (Bool) -> Void

    var body: some View {
        SettingsForm(pane: .micMute) {
            Section {
                SettingSwitch(
                    title: Strings.micUse, note: Strings.micUseNote, isOn: store.binding(\.mic.isOn))
            }
            if store.settings.mic.isOn, let mic = tools.micMute {
                Section(Strings.now) {
                    LabeledContent(mic.isMuted ? Strings.micMuted : Strings.micLive) {
                        Button(mic.isMuted ? Strings.micUnmute : Strings.micMute) { mic.toggle() }
                    }
                    if mic.hasFailed { Notice(text: Strings.micFailed) }
                }
                Section {
                    ShortcutRow(
                        title: Strings.micShortcut, shortcut: store.binding(\.mic.shortcut),
                        isTaken: mic.isShortcutTaken, setSuspended: setSuspended)
                    ShortcutRow(
                        title: Strings.micHold, shortcut: store.binding(\.mic.holdShortcut),
                        isTaken: mic.isHoldTaken, setSuspended: setSuspended)
                } footer: {
                    FormNote(Strings.micHoldNote)
                }
                Section {
                    SettingSwitch(
                        title: Strings.micMessage, note: Strings.micMessageNote,
                        isOn: store.binding(\.mic.showsMessage))
                    SettingSwitch(
                        title: Strings.micSign, note: Strings.micSignNote,
                        isOn: store.binding(\.mic.showsSign))
                } footer: {
                    FormNote(Strings.micFooter)
                }
            }
        }
    }
}
