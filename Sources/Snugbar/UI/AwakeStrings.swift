import Foundation
import SnugbarCore

extension Strings {
    static let awakeWhileOpen = "While an app is open"
    static let awakeUntilDownloaded = "Until a download is finished"
    static let awakeChooseFile = "Choose File…"
    static let awakeFileHelp =
        "Choose the unfinished file. Your Mac may sleep when it gets its final name, or doesn't grow for 2 minutes."
    static let awakeRules = "Automatic"
    static let awakeRulesFooter =
        "One that fits is enough. If you turn Keep awake off meanwhile, these wait until none of them fits any more. "
        + "They can't wake a Mac that is already asleep."
    static let awakeNoRules = "Keep your Mac awake by itself, for example while an app is open"
    static let awakeAddRule = "Add"
    static let awakeRuleApp = "While an app is open…"
    static let awakeNoDrives = "No external drive is connected"
    static let awakeOnlyInFront = "Only while it is in front"
    static let awakeNeedsCharger = "Only with the charger connected"
    static let awakeLoad = "Processor above"
    static let awakeLoadNote = "Starts after a minute of work, and ends about three minutes after it"
    static let awakeShown = "Settings shown"
    static let awakeHidden = "Settings hidden"
    static let awakeDays = "Days"
    static let awakeFrom = "From"
    static let awakeTo = "To"
    static let awakeFitsNow = "Keeps your Mac awake now"
    static let awakePaused = "Off. Automatic ones wait until none fits any more"
    static let awakeDarkWhenLocked = "Let it go dark while the Mac is locked"
    static let awakeEndsWithSleep = "End when the Mac goes to sleep"
    static let awakeEndsWithSleepNote =
        "When you choose Sleep or close the lid. Otherwise it goes on after waking"
    static let awakeAtLaunch = "Turn on when Snugbar opens"
    static let awakeSound = "Sound when it starts and ends"
    static let awakeFooter =
        "Keep awake also stops when your Mac gets too hot, or when you quit Snugbar."

    static let lidTitle = "Lid closed"
    static let lidUse = "Stay awake with the lid closed"
    static let lidUseNote = "While Keep awake is on. Without this, closing the lid puts your Mac to sleep"
    static let lidHours = "Longest time with the lid closed"
    static let lidApproval =
        "Allow it once: turn on Snugbar under “Allow in the Background” in System Settings."
    static let lidUnavailable =
        "macOS didn't accept the helper. It needs a signed Snugbar in the Applications folder."
    static let lidReady = "Ready. It works while Keep awake is on"
    static let lidHeld = "You can close the lid now"
    static let lidFooter =
        "Don't put a Mac that works into a bag: it can get very hot. It sleeps when it gets warm, below "
        + "\(percent(LidRules.lowestBattery)) battery, after the longest time, and within 3 minutes if Snugbar hangs. "
        + "The screen goes dark at once."
    static func hours(_ count: Int) -> String { count == 1 ? hour1 : "\(count) hours" }

    static func longer(_ length: AwakeLength) -> String { "\(length.title) longer" }

    /// Why the Mac is awake.
    @MainActor static func awake(_ awake: KeepAwake) -> String {
        if let app = awake.session?.app { return "Awake while \(app.name) is open" }
        if let file = awake.session?.file { return "Awake until “\(file.lastPathComponent)” is finished" }
        if awake.session == nil, let rule = awake.rule {
            let reason = title(of: rule)
            // The name of a day keeps its capital.
            return rule.kind == .schedule
                ? "Awake: \(reason)" : "Awake \(reason.prefix(1).lowercased() + reason.dropFirst())"
        }
        return Strings.awake(until: awake.end)
    }

    @MainActor static func asleep(_ awake: KeepAwake) -> String {
        awake.isPaused ? awakePaused : awake.stopped.map(awakeStopped) ?? awakeIdle
    }

    static func title(of kind: AwakeRule.Kind) -> String {
        switch kind {
        case .app: awakeWhileOpen
        case .screen: "While an external screen is connected"
        case .charger: "While the charger is connected"
        case .drive: "While a drive is connected"
        case .processor: "While the processor is busy"
        case .schedule: "At set times"
        }
    }

    static func title(of rule: AwakeRule) -> String {
        switch rule.kind {
        case .app:
            guard let app = rule.app else { return title(of: rule.kind) }
            return rule.onlyInFront ? "While \(app.name) is in front" : "While \(app.name) is open"
        case .drive:
            guard let drive = rule.drive else { return title(of: rule.kind) }
            return "While “\(drive.name)” is connected"
        case .processor: return "While the processor is above \(percent(rule.load))"
        case .screen, .charger: return title(of: rule.kind)
        case .schedule:
            return rule.from == rule.to
                ? "\(days(rule.days)), all day"
                : "\(days(rule.days)), \(clock(rule.from)) to \(clock(rule.to))"
        }
    }

    static func days(_ days: Set<Int>) -> String {
        switch days {
        case []: "No day"
        case Set(1...7): "Every day"
        case Set(2...6): "Monday to Friday"
        default:
            ordered().filter(days.contains).map { Calendar.current.shortWeekdaySymbols[$0 - 1] }
                .joined(separator: ", ")
        }
    }

    /// The days of the week, with the first one the user is used to.
    static func ordered(_ calendar: Calendar = .current) -> [Int] {
        (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
    }

    static func clock(_ minutes: Int) -> String {
        date(minutes).formatted(date: .omitted, time: .shortened)
    }

    /// This time on a day without a clock change.
    static func date(_ minutes: Int) -> Date {
        Calendar.current.date(
            from: DateComponents(year: 2026, month: 1, day: 15, hour: minutes / 60, minute: minutes % 60))
            ?? .now
    }
}
