import SnugbarCore
import SwiftUI

struct MirrorPane: View {
    let store: ConfigStore
    let tools: ToolHost
    let setSuspended: @MainActor (Bool) -> Void
    @State private var cameras: [CameraChoice] = []

    var body: some View {
        SettingsForm(pane: .mirror) {
            Section {
                SettingSwitch(
                    title: Strings.mirrorUse, note: Strings.mirrorUseNote, isOn: store.binding(\.mirror.isOn))
            }
            if store.settings.mirror.isOn, let mirror = tools.mirror {
                Section {
                    LabeledContent(Strings.mirrorLook) {
                        Button(mirror.isOpen ? Strings.close : Strings.mirrorOpen) { mirror.toggle() }
                    }
                    ShortcutRow(
                        title: Strings.mirrorShortcut, shortcut: store.binding(\.mirror.shortcut),
                        isTaken: mirror.isShortcutTaken, setSuspended: setSuspended)
                }
                Section {
                    SettingChoice(
                        title: Strings.mirrorCamera, values: [nil] + choices.map(\.id), isMenu: true,
                        selection: store.binding(\.mirror.camera)
                    ) { id in
                        Text(choices.first { $0.id == id }?.name ?? Strings.automatic)
                    }
                    SettingSwitch(
                        title: Strings.mirrorFlip, note: Strings.mirrorFlipNote,
                        isOn: store.binding(\.mirror.isMirrored))
                    SettingChoice(
                        title: Strings.mirrorShape, values: MirrorSettings.Shape.allCases,
                        selection: store.binding(\.mirror.shape)
                    ) {
                        Text($0 == .circle ? Strings.circle : Strings.rounded)
                    }
                    SettingChoice(
                        title: Strings.mirrorSize, values: MirrorSettings.Size.allCases,
                        selection: store.binding(\.mirror.size)
                    ) {
                        Text(Strings.title(of: $0))
                    }
                    SettingChoice(
                        title: Strings.mirrorCloses, values: MirrorSettings.closings, isMenu: true,
                        selection: store.binding(\.mirror.closesAfter)
                    ) {
                        Text($0 == MirrorSettings.never ? Strings.never : Strings.afterSeconds($0))
                    }
                } footer: {
                    FormNote(Strings.mirrorFooter)
                }
            }
        }
        .onAppear { cameras = LiveCamera.all }
    }

    /// With a chosen camera that isn't connected now.
    private var choices: [CameraChoice] {
        guard let chosen = store.settings.mirror.camera, !cameras.contains(where: { $0.id == chosen }) else {
            return cameras
        }
        return cameras + [CameraChoice(id: chosen, name: Strings.mirrorMissing)]
    }
}
