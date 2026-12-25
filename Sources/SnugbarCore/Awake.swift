import Foundation

public enum AwakeLength: String, Codable, CaseIterable, Sendable {
    case minutes15, hour1, hours2, hours5, untilOff

    /// Nil has no end.
    public var seconds: TimeInterval? {
        switch self {
        case .minutes15: 15 * 60
        case .hour1: 3600
        case .hours2: 2 * 3600
        case .hours5: 5 * 3600
        case .untilOff: nil
        }
    }
}

public struct AwakeSettings: Codable, Equatable, Sendable {
    /// A plain number, so a missing value in the file is never taken for "no limit".
    public static let noLimit = 0
    public static let batteryLimits = [noLimit, 10, 20, 30, 50]

    /// Whether the tool exists at all. Being awake right now is never saved.
    public var isOn = false
    /// For the button and the shortcut. The menu offers every length.
    public var length = AwakeLength.hour1
    public var keepsScreenOn = true
    /// Percent.
    public var batteryLimit = 20
    public var showsSign = true
    public var rules: [AwakeRule] = []
    /// Even when the screen is kept on otherwise.
    public var darkWhenLocked = false
    public var endsWithSleep = false
    public var startsAtLaunch = false
    public var playsSound = false
    /// Also needs the user's yes in System Settings, once.
    public var worksWithLidClosed = false
    public var lidHours = 2
    public var shortcut: Shortcut?

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? isOn
        length = (try? values.decode(AwakeLength.self, forKey: .length)) ?? length
        keepsScreenOn = (try? values.decode(Bool.self, forKey: .keepsScreenOn)) ?? keepsScreenOn
        let limit = (try? values.decode(Int.self, forKey: .batteryLimit)) ?? batteryLimit
        if Self.batteryLimits.contains(limit) { batteryLimit = limit }
        showsSign = (try? values.decode(Bool.self, forKey: .showsSign)) ?? showsSign
        // A rule of a newer version is left out, and the others stay.
        rules = ((try? values.decode([Readable].self, forKey: .rules)) ?? []).compactMap(\.rule)
        darkWhenLocked = (try? values.decode(Bool.self, forKey: .darkWhenLocked)) ?? darkWhenLocked
        endsWithSleep = (try? values.decode(Bool.self, forKey: .endsWithSleep)) ?? endsWithSleep
        startsAtLaunch = (try? values.decode(Bool.self, forKey: .startsAtLaunch)) ?? startsAtLaunch
        worksWithLidClosed =
            (try? values.decode(Bool.self, forKey: .worksWithLidClosed)) ?? worksWithLidClosed
        if let hours = try? values.decode(Int.self, forKey: .lidHours), LidRules.hours.contains(hours) {
            lidHours = hours
        }
        playsSound = (try? values.decode(Bool.self, forKey: .playsSound)) ?? playsSound
        let recorded = try? values.decode(Shortcut.self, forKey: .shortcut)
        shortcut = recorded?.isSafeEverywhere == true ? recorded : nil
    }

    private struct Readable: Decodable {
        let rule: AwakeRule?
        init(from decoder: any Decoder) { rule = try? AwakeRule(from: decoder) }
    }
}

public struct Battery: Equatable, Sendable {
    public let percent: Int
    public let isPluggedIn: Bool

    public init(percent: Int, isPluggedIn: Bool) {
        self.percent = percent
        self.isPluggedIn = isPluggedIn
    }
}

/// Why the Mac may sleep again without the user asking for it.
public enum AwakeStop: Equatable, Sendable {
    /// The time is over, or what it waited for.
    case done
    case battery, heat
    /// macOS refused.
    case failed
}

public enum AwakeRules {
    /// - Parameters:
    ///   - end: nil has no end.
    ///   - battery: nil for a Mac without one.
    public static func stop(end: Date?, now: Date, battery: Battery?, limit: Int, isHot: Bool) -> AwakeStop? {
        if let end, now >= end { return .done }
        if isHot { return .heat }
        if let battery, !battery.isPluggedIn, limit != AwakeSettings.noLimit, battery.percent < limit {
            return .battery
        }
        return nil
    }

    /// The next time the clock shows this hour and minute, today or tomorrow.
    public static func next(hour: Int, minute: Int, after now: Date, calendar: Calendar = .current) -> Date? {
        calendar.nextDate(
            after: now, matching: DateComponents(hour: hour, minute: minute, second: 0),
            matchingPolicy: .nextTime)
    }
}
