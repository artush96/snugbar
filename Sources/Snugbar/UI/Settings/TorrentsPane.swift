import SnugbarCore
import SwiftUI

struct TorrentsPane: View {
    let store: ConfigStore
    let tools: ToolHost

    private var settings: TorrentSettings { store.settings.torrents }

    var body: some View {
        SettingsForm(pane: .torrents) {
            Section {
                SettingSwitch(
                    title: Strings.torrentsUse, note: Strings.torrentsUseNote,
                    isOn: store.binding(\.torrents.isOn))
            } footer: {
                FormNote(Strings.torrentsFooter)
            }
            if settings.isOn, let tool = tools.torrents {
                Section {
                    LabeledContent(Strings.torrents) {
                        Button(Strings.openWindow) { tools.openWindow?(.torrents) }
                    }
                    LabeledContent {
                        Button(Strings.chooseFolder) {
                            guard let folder = FolderPicker.choose() else { return }
                            store.edit { $0.settings.torrents.folder = folder }
                        }
                    } label: {
                        SettingLabel(
                            title: Strings.torrentsPlace,
                            note: (tool.target as NSString).abbreviatingWithTildeInPath)
                    }
                    LabeledContent {
                        Button(Strings.torrentsOwn) { Torrents.becomeOwner() }
                    } label: {
                        SettingLabel(title: Strings.torrentsOwner, note: Strings.torrentsOwnerNote)
                    }
                    choice(Strings.torrentsAtOnce, nil, TorrentSettings.counts, \.torrents.atOnce) { "\($0)" }
                    choice(
                        Strings.torrentsRatio, Strings.torrentsRatioNote, TorrentSettings.ratios,
                        \.torrents.ratio, Strings.ratio)
                    SettingSwitch(
                        title: Strings.torrentsStayAwake, isOn: store.binding(\.torrents.staysAwake))
                    SettingSwitch(title: Strings.torrentsTell, isOn: store.binding(\.torrents.tellsWhenDone))
                }
                speed
                Section {
                    SettingSwitch(
                        title: Strings.torrentsOnlyVPN, note: Strings.torrentsOnlyVPNNote,
                        isOn: store.binding(\.torrents.onlyVPN))
                    if settings.onlyVPN {
                        Text(tool.hasVPN ? Strings.torrentsVPNFound : Strings.torrentsVPNMissing)
                            .foregroundStyle(Theme.Palette.onWindowMuted)
                    }
                    SettingSwitch(
                        title: Strings.torrentsDHT, note: Strings.torrentsDHTNote,
                        isOn: store.binding(\.torrents.usesDHT))
                }
            }
        }
    }

    private var speed: some View {
        Section(Strings.torrentsSpeed) {
            limit(Strings.torrentsDown, \.torrents.down)
            limit(Strings.torrentsUp, \.torrents.up)
            SettingSwitch(
                title: Strings.torrentsSlow, note: Strings.torrentsSlowNote,
                isOn: store.binding(\.torrents.isSlow))
            limit(Strings.torrentsSlowDown, \.torrents.slowDown)
            limit(Strings.torrentsSlowUp, \.torrents.slowUp)
            SettingSwitch(
                title: Strings.torrentsSlowTimes, isOn: store.binding(\.torrents.hasSlowTimes))
            if settings.hasSlowTimes {
                TimePlanRows(rule: settings.slowTimes) { change in
                    store.edit { change(&$0.settings.torrents.slowTimes) }
                }
            }
        }
    }

    private func limit(_ title: String, _ path: WritableKeyPath<AppSettings, Int> & Sendable) -> some View {
        choice(title, nil, TorrentSettings.speeds, path, Strings.speedLimit)
    }

    private func choice(
        _ title: String, _ note: String?, _ values: [Int],
        _ path: WritableKeyPath<AppSettings, Int> & Sendable, _ text: @escaping (Int) -> String
    ) -> some View {
        SettingChoice(
            title: title, note: note, values: values, isMenu: true, selection: store.binding(path)
        ) {
            Text(text($0))
        }
    }
}
