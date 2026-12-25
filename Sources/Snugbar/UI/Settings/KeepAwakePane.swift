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
                Section(Strings.now) {
                    now(awake)
                    until(awake)
                    LabeledContent(Strings.awakeUntilDownloaded) {
                        Button(Strings.awakeChooseFile) { AwakeDownload.choose(for: awake) }
                    }
                }
                AwakeRuleSection(store: store, awake: awake)
                if awake.hasLid { AwakeLidSection(store: store, awake: awake) }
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
                    if settings.keepsScreenOn {
                        SettingSwitch(
                            title: Strings.awakeDarkWhenLocked, isOn: store.binding(\.awake.darkWhenLocked))
                    }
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
                        title: Strings.awakeEndsWithSleep, note: Strings.awakeEndsWithSleepNote,
                        isOn: store.binding(\.awake.endsWithSleep))
                    SettingSwitch(
                        title: Strings.awakeAtLaunch, isOn: store.binding(\.awake.startsAtLaunch))
                    SettingSwitch(title: Strings.awakeSound, isOn: store.binding(\.awake.playsSound))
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
            Text(
                awake.isAwake
                    ? Strings.awake(awake) : awake.isPaused ? Strings.awakePaused : Strings.awakeIdle)
        }
        if let stopped = awake.stopped, stopped != .done { Notice(text: Strings.awakeStopped(stopped)) }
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

/// Working on with the lid closed, and what macOS needs for it.
struct AwakeLidSection: View {
    let store: ConfigStore
    let awake: KeepAwake

    var body: some View {
        Section {
            SettingSwitch(
                title: Strings.lidUse, note: Strings.lidUseNote,
                isOn: store.binding(\.awake.worksWithLidClosed))
            if store.settings.awake.worksWithLidClosed {
                switch awake.lidStatus {
                case .needsApproval:
                    LabeledContent(Strings.lidApproval) {
                        Button(Strings.openLoginItems, action: LoginItem.openSystemSettings)
                    }
                case .unavailable: Notice(text: Strings.lidUnavailable)
                case .off: EmptyView()
                case .ready:
                    Text(awake.isLidHeld ? Strings.lidHeld : Strings.lidReady)
                        .foregroundStyle(Theme.Palette.onWindowMuted)
                }
                SettingChoice(
                    title: Strings.lidHours, values: LidRules.hours, isMenu: true,
                    selection: store.binding(\.awake.lidHours)
                ) {
                    Text(Strings.hours($0))
                }
            }
        } header: {
            Text(Strings.lidTitle)
        } footer: {
            FormNote(Strings.lidFooter)
        }
        .onAppear { awake.lookAtLidStatus() }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in awake.lookAtLidStatus() }
    }
}

/// Asks for the file of a running download.
@MainActor
enum AwakeDownload {
    static func choose(for awake: KeepAwake) {
        let panel = NSOpenPanel()
        panel.message = Strings.awakeFileHelp
        panel.prompt = Strings.awakeStart
        panel.directoryURL = .downloadsDirectory
        NSApplication.shared.activate()
        guard panel.runModal() == .OK, let file = panel.url else { return }
        awake.turnOn(untilDownloaded: file)
    }
}

extension AwakeLength {
    /// How much longer it can be made while it runs.
    static let extensions = [minutes15, hour1]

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
