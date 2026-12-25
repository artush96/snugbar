import SnugbarCore
import SwiftUI

struct RulesPane: View {
    let store: ConfigStore
    let tools: ToolHost

    var body: some View {
        SettingsForm(pane: .rules) {
            Section {
                SettingSwitch(
                    title: Strings.rulesUse, note: Strings.rulesUseNote, isOn: store.binding(\.rules.isOn))
                if store.settings.rules.isOn {
                    SettingSwitch(title: Strings.rulesPause, isOn: store.binding(\.rules.isPaused))
                }
            }
            if store.settings.rules.isOn, let tool = tools.rules {
                RuleSections(store: store, tool: tool)
                Section {
                    choice(Strings.rulesWait, Strings.rulesWaitNote, RulesSettings.waits, \.rules.wait) {
                        Strings.minutes($0)
                    }
                    choice(Strings.rulesAsk, Strings.rulesAskNote, RulesSettings.limits, \.rules.asksFrom) {
                        Strings.files($0)
                    }
                    choice(Strings.rulesDiaryAge, nil, RulesSettings.ages, \.rules.keepsDiaryFor) {
                        Strings.forDays($0)
                    }
                    LabeledContent(Strings.diaryTab) {
                        Button(Strings.openWindow) { tools.openWindow?(.rules) }
                    }
                } footer: {
                    FormNote(Strings.rulesFooter)
                }
            }
        }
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
