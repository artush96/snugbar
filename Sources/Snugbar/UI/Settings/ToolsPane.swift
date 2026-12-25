import SnugbarCore
import SwiftUI

/// Every part of the app with its switch.
struct ToolsPane: View {
    let model: PadModel
    let place: SettingsPlace
    let setPadEnabled: @MainActor (Bool) -> Void

    private var store: ConfigStore { model.store }

    var body: some View {
        SettingsForm(pane: .tools) {
            Section {
                row(
                    .pad, Strings.trackpadPad, Strings.toolPadNote, symbol: "rectangle.grid.3x2",
                    isOn: Binding(get: { model.isEnabled }, set: { setPadEnabled($0) }))
                row(
                    .saving, Strings.historyTitle, Strings.toolHistoryNote, symbol: "list.clipboard",
                    isOn: store.binding(\.clipboard.isOn))
                ForEach(ToolID.allCases, id: \.self) { tool in
                    let pane = SettingsPane(tool)
                    row(pane, pane.title, tool.note, symbol: pane.symbol, isOn: store.binding(tool.isOn))
                }
            } footer: {
                FormNote(Strings.toolsFooter)
            }
            let withIcon = ToolID.withOwnIcon.filter(store.settings.isOn)
            if !withIcon.isEmpty || store.settings.mic.isOn {
                Section {
                    ForEach(withIcon, id: \.self) { tool in
                        SettingSwitch(
                            title: SettingsPane(tool).title,
                            isOn: Binding {
                                store.settings.ownIcons.contains(tool)
                            } set: { isOn in
                                store.edit {
                                    if isOn {
                                        $0.settings.ownIcons.insert(tool)
                                    } else {
                                        $0.settings.ownIcons.remove(tool)
                                    }
                                }
                            })
                    }
                    if store.settings.mic.isOn {
                        SettingSwitch(
                            title: Strings.micMutePane, note: Strings.micSign,
                            isOn: store.binding(\.mic.showsSign))
                    }
                } header: {
                    Text(Strings.ownIcons)
                } footer: {
                    FormNote(Strings.ownIconsNote)
                }
            }
        }
    }

    private func row(
        _ pane: SettingsPane, _ title: String, _ note: String, symbol: String, isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: Theme.Space.medium) {
            Image(systemName: symbol)
                .font(Theme.Typeface.smallIcon)
                .frame(width: Theme.Size.rowIcon)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(note).font(.subheadline).foregroundStyle(Theme.Palette.onWindowMuted)
            }
            Spacer(minLength: Theme.Space.medium)
            Button(Strings.toolSettings) { place.pane = pane }
                .accessibilityLabel(Strings.settings(of: title))
            Toggle(title, isOn: isOn).labelsHidden().tint(Theme.Palette.switchOn)
        }
    }
}

extension ToolID {
    fileprivate var note: String {
        switch self {
        case .keepAwake: Strings.toolAwakeNote
        case .micMute: Strings.toolMicNote
        case .watch: Strings.toolWatchNote
        case .mirror: Strings.toolMirrorNote
        case .mouse: Strings.toolMouseNote
        case .keys: Strings.toolKeysNote
        case .uninstaller: Strings.toolUninstallerNote
        case .cleaner: Strings.toolCleanerNote
        case .stats: Strings.toolStatsNote
        case .background: Strings.toolBackgroundNote
        case .archives: Strings.toolArchivesNote
        case .rules: Strings.toolRulesNote
        case .torrents: Strings.toolTorrentsNote
        case .notch: Strings.toolNotchNote
        case .dock: Strings.toolDockNote
        }
    }

    fileprivate var isOn: WritableKeyPath<AppSettings, Bool> & Sendable {
        switch self {
        case .keepAwake: \.awake.isOn
        case .micMute: \.mic.isOn
        case .watch: \.watch.isOn
        case .mirror: \.mirror.isOn
        case .mouse: \.mouse.isOn
        case .keys: \.keys.isOn
        case .uninstaller: \.uninstaller.isOn
        case .cleaner: \.cleaner.isOn
        case .stats: \.stats.isOn
        case .background: \.background.isOn
        case .archives: \.archives.isOn
        case .torrents: \.torrents.isOn
        case .rules: \.rules.isOn
        case .notch: \.notch.isOn
        case .dock: \.dock.isOn
        }
    }
}
