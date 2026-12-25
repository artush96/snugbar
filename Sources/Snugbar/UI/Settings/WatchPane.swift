import SnugbarCore
import SwiftUI

struct WatchPane: View {
    let store: ConfigStore
    let tools: ToolHost
    @State private var isClearing = false

    /// Enough to find something recent without a page that never ends.
    private static let shownUses = 50

    var body: some View {
        SettingsForm(pane: .watch) {
            Section {
                SettingSwitch(
                    title: Strings.watchUse, note: Strings.watchUseNote, isOn: store.binding(\.watch.isOn))
            }
            if store.settings.watch.isOn, let watch = tools.watch {
                Section {
                    LabeledContent(Strings.watchHistory) {
                        Button(Strings.openWindow) { tools.openWindow?(.watch) }
                    }
                }
                Section(Strings.watchList) { list(watch) }
                Section {
                    SettingSwitch(title: Strings.watchMic, isOn: store.binding(\.watch.watchesMic))
                    SettingSwitch(
                        title: Strings.watchCamera, note: Strings.watchCameraNote,
                        isOn: store.binding(\.watch.watchesCamera))
                    SettingChoice(
                        title: Strings.watchTell, values: WatchSettings.Tell.allCases, isMenu: true,
                        selection: store.binding(\.watch.tell)
                    ) {
                        Text(Strings.title(of: $0))
                    }
                    SettingChoice(
                        title: Strings.watchAge, values: WatchSettings.ages, isMenu: true,
                        selection: store.binding(\.watch.maxAge)
                    ) {
                        Text(Strings.age($0))
                    }
                } footer: {
                    FormNote(Strings.watchFooter)
                }
            }
        }
        .alert(Strings.watchClearAsk, isPresented: $isClearing) {
            Button(Strings.delete, role: .destructive) { tools.watch?.clear() }
            Button(Strings.cancel, role: .cancel) {}
        }
    }

    @ViewBuilder private func list(_ watch: DeviceWatch) -> some View {
        if watch.log.uses.isEmpty {
            Text(Strings.watchEmpty).foregroundStyle(Theme.Palette.onWindowMuted)
        } else {
            ForEach(watch.log.uses.prefix(Self.shownUses)) { use in
                row(use, isRunning: watch.log.running.contains(use.id))
            }
            LabeledContent(Strings.watchCount(watch.log.uses.count)) {
                Button(Strings.watchClear) { isClearing = true }
            }
        }
    }

    private func row(_ use: DeviceUse, isRunning: Bool) -> some View {
        HStack(spacing: Theme.Space.medium) {
            Image(systemName: use.user.device.symbol)
                .frame(width: Theme.Size.smallIcon)
                .accessibilityLabel(Strings.title(of: use.user.device))
            VStack(alignment: .leading, spacing: 2) {
                Text(Strings.name(of: use.user))
                Text(Strings.moment(use)).font(.subheadline).foregroundStyle(Theme.Palette.onWindowMuted)
            }
            Spacer(minLength: Theme.Space.medium)
            Text(Strings.length(of: use, isRunning: isRunning))
                .foregroundStyle(isRunning ? Theme.Palette.granted : Theme.Palette.onWindowMuted)
        }
        .accessibilityElement(children: .combine)
    }
}
