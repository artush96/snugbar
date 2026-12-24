import SnugbarCore
import SwiftUI

struct MousePane: View {
    let store: ConfigStore
    let tools: ToolHost
    let allowAccess: @MainActor () -> Void
    @State private var isChoosingApp = false

    private var settings: MouseSettings { store.settings.mouse }

    var body: some View {
        SettingsForm(pane: .mouse) {
            Section {
                SettingSwitch(
                    title: Strings.mouseUse, note: Strings.mouseUseNote, isOn: store.binding(\.mouse.isOn))
                if settings.isOn, let mouse = tools.mouse {
                    switch mouse.state {
                    case .working:
                        Label(Strings.mouseWorking, systemImage: "checkmark")
                            .foregroundStyle(Theme.Palette.granted)
                    case .noMouse: Text(Strings.mouseNone).foregroundStyle(Theme.Palette.onWindowMuted)
                    case .refused:
                        LabeledContent(Strings.mouseRefused) {
                            Button(Strings.allowAccess + "…", action: allowAccess)
                        }
                    }
                }
            }
            if settings.isOn {
                Section(Strings.mouseWheel) {
                    SettingSwitch(
                        title: Strings.mouseReverse, note: Strings.mouseReverseNote,
                        isOn: store.binding(\.mouse.reverses))
                    SettingSwitch(
                        title: Strings.mouseSideways, isOn: store.binding(\.mouse.reversesSideways))
                    SettingChoice(
                        title: Strings.mouseLines, values: MouseSettings.lineCounts, isMenu: true,
                        selection: store.binding(\.mouse.lines)
                    ) {
                        Text($0 == MouseSettings.asMac ? Strings.asMac : $0.formatted())
                    }
                }
                Section(Strings.mouseButtons) {
                    button(Strings.mouseMiddle, \.mouse.middle)
                    button(Strings.mouseFourth, \.mouse.fourth)
                    button(Strings.mouseFifth, \.mouse.fifth)
                }
                Section {
                    LabeledContent(Strings.mouseExcluded) {
                        Button(Strings.addApp) { isChoosingApp = true }
                    }
                    if !settings.excludedApps.isEmpty {
                        AppChips(apps: settings.excludedApps) { app in
                            store.edit { $0.settings.mouse.excludedApps.removeAll { $0.id == app.id } }
                        }
                    }
                } footer: {
                    FormNote(Strings.mouseFooter)
                }
            }
        }
        .sheet(isPresented: $isChoosingApp) {
            AppPicker { app in
                store.edit { $0.settings.mouse.exclude(LinkedApp(bundleID: app.bundleID, name: app.name)) }
            }
        }
    }

    private func button(
        _ title: String, _ path: WritableKeyPath<AppSettings, MouseButtonUse> & Sendable
    ) -> some View {
        SettingChoice(
            title: title, values: MouseButtonUse.allCases, isMenu: true, selection: store.binding(path)
        ) {
            Text(Strings.title(of: $0))
        }
    }
}
