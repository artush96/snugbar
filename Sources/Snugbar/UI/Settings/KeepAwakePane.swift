import SnugbarCore
import SwiftUI

/// Keeps the Mac from sleeping, now or with a button later.
struct KeepAwakePane: View {
    let store: ConfigStore
    let tools: ToolHost
    let setSuspended: @MainActor (Bool) -> Void
    @State private var time = Date.now.addingTimeInterval(3600)
    private let hasBattery = PowerReader().battery != nil

    private var settings: AwakeSettings { store.settings.awake }

    var body: some View {
        SettingsForm(pane: .keepAwake) {
            Section {
                SettingSwitch(
                    title: Strings.awakeUse, note: Strings.awakeUseNote, isOn: store.binding(\.awake.isOn))
            }
            if settings.isOn, let awake = tools.awake {
                Section(Strings.awakeNow) {
                    now(awake)
                    until(awake)
                }
                Section {
                    SettingChoice(
                        title: Strings.awakeLength, note: Strings.awakeLengthNote,
                        values: AwakeLength.allCases, isMenu: true, selection: store.binding(\.awake.length)
                    ) {
                        Text($0.title)
                    }
                    SettingSwitch(
                        title: Strings.awakeScreen, note: Strings.awakeScreenNote,
                        isOn: store.binding(\.awake.keepsScreenOn))
                    if hasBattery {
                        SettingChoice(
                            title: Strings.awakeBattery, note: Strings.awakeBatteryNote,
                            values: AwakeSettings.batteryLimits, isMenu: true,
                            selection: store.binding(\.awake.batteryLimit)
                        ) {
                            Text($0 == AwakeSettings.noLimit ? Strings.off : Strings.percent($0))
                        }
                    }
                    SettingSwitch(
                        title: Strings.awakeSign, note: Strings.awakeSignNote,
                        isOn: store.binding(\.awake.showsSign))
                    ShortcutRow(
                        title: Strings.awakeShortcut, shortcut: store.binding(\.awake.shortcut),
                        isTaken: awake.isShortcutTaken, setSuspended: setSuspended)
                } footer: {
                    FormNote(Strings.awakeFooter)
                }
            }
        }
    }

    @ViewBuilder private func now(_ awake: KeepAwake) -> some View {
        LabeledContent {
            if awake.isAwake {
                Button(Strings.awakeTurnOff) { awake.turnOff() }
            } else {
                Button(Strings.awakeStart) { awake.turnOn(for: settings.length) }
            }
        } label: {
            Text(awake.isAwake ? Strings.awake(until: awake.end) : Strings.awakeIdle)
        }
        if let stopped = awake.stopped, stopped != .time { Notice(text: Strings.awakeStopped(stopped)) }
    }

    private func until(_ awake: KeepAwake) -> some View {
        LabeledContent(Strings.awakeUntilTime) {
            HStack(spacing: Theme.Space.small) {
                DatePicker(Strings.awakeUntilTime, selection: $time, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                Button(Strings.start) {
                    let chosen = Calendar.current.dateComponents([.hour, .minute], from: time)
                    guard let hour = chosen.hour, let minute = chosen.minute,
                        let end = AwakeRules.next(hour: hour, minute: minute, after: .now)
                    else { return }
                    awake.turnOn(until: end)
                }
                .accessibilityLabel(Strings.awakeUntilTime)
            }
        }
    }
}

extension AwakeLength {
    var title: String {
        switch self {
        case .minutes15: Strings.minutes15
        case .hour1: Strings.hour1
        case .hours2: Strings.hours2
        case .hours5: Strings.hours5
        case .untilOff: Strings.untilOff
        }
    }
}
