import SnugbarCore
import SwiftUI

struct StatsPane: View {
    let store: ConfigStore
    let tools: ToolHost

    private var settings: StatsSettings { store.settings.stats }

    var body: some View {
        SettingsForm(pane: .stats) {
            Section {
                SettingSwitch(
                    title: Strings.statsUse, note: Strings.statsUseNote, isOn: store.binding(\.stats.isOn))
            }
            if settings.isOn, let stats = tools.stats {
                Section(Strings.now) {
                    HStack {
                        let parts = StatKind.allCases.filter(settings.shown.contains)
                            .map { StatPart($0, stats: stats) }
                        if parts.isEmpty {
                            Text(Strings.statsNothing).foregroundStyle(Theme.Palette.onWindowMuted)
                        } else {
                            Image(nsImage: StatPart.image(parts, look: settings.look))
                                .renderingMode(.template)
                                .accessibilityLabel(
                                    parts.map { "\($0.kind.title) \($0.spoken)" }.joined(separator: ", "))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Space.small)
                }
                Section(Strings.statsShown) {
                    ForEach(StatKind.allCases, id: \.self) { kind in
                        if kind != .battery || stats.battery != nil {
                            SettingSwitch(
                                title: kind.title,
                                isOn: Binding(
                                    get: { settings.shown.contains(kind) },
                                    set: { isOn in
                                        store.edit {
                                            if isOn {
                                                $0.settings.stats.shown.insert(kind)
                                            } else {
                                                $0.settings.stats.shown.remove(kind)
                                            }
                                        }
                                    }))
                        }
                    }
                }
                Section {
                    SettingChoice(
                        title: Strings.statsLook, values: StatsSettings.Look.allCases,
                        selection: store.binding(\.stats.look)
                    ) {
                        Text(Strings.title(of: $0))
                    }
                    SettingChoice(
                        title: Strings.statsInterval, note: Strings.statsIntervalNote,
                        values: StatsSettings.intervals, isMenu: true,
                        selection: store.binding(\.stats.interval)
                    ) {
                        Text(Strings.seconds(Double($0)))
                    }
                }
                Section {
                    SettingSwitch(
                        title: Strings.statsTellProcessor, isOn: store.binding(\.stats.tellsProcessor))
                    SettingSwitch(title: Strings.statsTellDisk, isOn: store.binding(\.stats.tellsDisk))
                    if stats.battery != nil {
                        SettingSwitch(
                            title: Strings.statsTellBattery, isOn: store.binding(\.stats.tellsBattery))
                    }
                } header: {
                    Text(Strings.statsAlerts)
                } footer: {
                    FormNote(Strings.statsFooter)
                }
            }
        }
    }
}
