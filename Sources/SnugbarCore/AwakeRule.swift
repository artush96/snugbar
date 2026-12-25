import Foundation

/// Keeps the Mac awake by itself while something is true. One rule that fits is enough.
public struct AwakeRule: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case app, screen, charger, drive, processor, schedule
    }

    public static let loads = [25, 50, 75]
    public static let minutesPerDay = 24 * 60

    public let id: UUID
    public let kind: Kind
    public var isOn = true
    public var app: LinkedApp?
    /// Otherwise it is enough that the app is open.
    public var onlyInFront = false
    public var drive: AwakeDrive?
    /// Percent of the whole processor.
    public var load = 50
    /// As `Calendar` counts them: 1 is Sunday.
    public var days: Set<Int> = [2, 3, 4, 5, 6]
    /// Minutes after midnight. An end before the start is on the next day. The same twice is a whole day.
    public var from = 9 * 60
    public var to = 18 * 60
    public var needsCharger = false

    public init(_ kind: Kind, app: LinkedApp? = nil, drive: AwakeDrive? = nil) {
        id = UUID()
        self.kind = kind
        self.app = app
        self.drive = drive
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        kind = try values.decode(Kind.self, forKey: .kind)
        id = (try? values.decode(UUID.self, forKey: .id)) ?? UUID()
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? false
        app = try? values.decode(LinkedApp.self, forKey: .app)
        onlyInFront = (try? values.decode(Bool.self, forKey: .onlyInFront)) ?? onlyInFront
        drive = try? values.decode(AwakeDrive.self, forKey: .drive)
        if let saved = try? values.decode(Int.self, forKey: .load), Self.loads.contains(saved) {
            load = saved
        }
        if let saved = try? values.decode(Set<Int>.self, forKey: .days) { days = saved.intersection(1...7) }
        let day = 0..<Self.minutesPerDay
        if let saved = try? values.decode(Int.self, forKey: .from), day.contains(saved) { from = saved }
        if let saved = try? values.decode(Int.self, forKey: .to), day.contains(saved) { to = saved }
        needsCharger = (try? values.decode(Bool.self, forKey: .needsCharger)) ?? needsCharger
    }
}

public struct AwakeDrive: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// What the rules look at. Only what a rule needs is filled in.
public struct AwakeFacts: Equatable, Sendable {
    public var running: Set<String> = []
    public var inFront: String?
    public var hasOtherScreen = false
    /// Also for a Mac without a battery.
    public var isPluggedIn = false
    public var drives: Set<String> = []
    public init() {}
}

extension AwakeRule {
    /// - Parameter isBusy: whether the processor is above the limit of this rule.
    public func fits(_ facts: AwakeFacts, isBusy: Bool, now: Date, calendar: Calendar = .current) -> Bool {
        guard isOn, !needsCharger || facts.isPluggedIn else { return false }
        switch kind {
        case .app:
            guard let app else { return false }
            return onlyInFront ? facts.inFront == app.bundleID : facts.running.contains(app.bundleID)
        case .screen: return facts.hasOtherScreen
        case .charger: return facts.isPluggedIn
        case .drive: return drive.map { facts.drives.contains($0.id) } ?? false
        case .processor: return isBusy
        case .schedule:
            let parts = calendar.dateComponents([.weekday, .hour, .minute], from: now)
            let today = parts.weekday ?? 1
            let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            if from < to { return days.contains(today) && minute >= from && minute < to }
            if from == to { return days.contains(today) }
            let yesterday = today == 1 ? 7 : today - 1
            return days.contains(today) && minute >= from || days.contains(yesterday) && minute < to
        }
    }

    /// When a time plan has to be looked at again.
    public func nextChange(after now: Date, calendar: Calendar = .current) -> Date? {
        guard isOn, kind == .schedule else { return nil }
        let times = from == to ? [0] : [from, to]
        return times.compactMap {
            AwakeRules.next(hour: $0 / 60, minute: $0 % 60, after: now, calendar: calendar)
        }.min()
    }
}

/// Whether the processor works hard for longer. A short pause between two parts of a build is not the end.
public struct LoadMeter: Equatable, Sendable {
    /// Seconds between two readings.
    public static let step: TimeInterval = 10
    static let toStart = 6
    static let toStop = 18

    private var loads: [Double] = []
    private var busy: Set<Int> = []
    public init() {}

    public mutating func add(_ load: Double) {
        loads.append(load * 100)
        if loads.count > Self.toStop { loads.removeFirst() }
        for limit in AwakeRule.loads {
            if loads.count >= Self.toStart, average(of: Self.toStart) >= Double(limit) {
                busy.insert(limit)
            } else if average(of: Self.toStop) < Double(limit) {
                busy.remove(limit)
            }
        }
    }

    public func isBusy(above limit: Int) -> Bool { busy.contains(limit) }

    private func average(of count: Int) -> Double {
        let last = loads.suffix(count)
        return last.reduce(0, +) / Double(max(last.count, 1))
    }
}

/// How a file looked at one moment.
public struct DownloadMark: Equatable, Sendable {
    public let size: Int64
    public let changed: Date?

    public init(size: Int64, changed: Date?) {
        self.size = size
        self.changed = changed
    }
}

/// A download is over when its file got its final name, or didn't change for a while.
public struct DownloadWatch: Equatable, Sendable {
    /// Seconds between two looks.
    public static let step: TimeInterval = 5
    public static let quiet: TimeInterval = 120

    private var last: DownloadMark
    private var since: Date

    public init(_ mark: DownloadMark, now: Date) {
        last = mark
        since = now
    }

    /// - Parameter mark: nil when the file is gone.
    public mutating func isOver(_ mark: DownloadMark?, now: Date) -> Bool {
        guard let mark else { return true }
        // The clock was set back.
        if mark != last || now < since {
            last = mark
            since = now
        }
        return now.timeIntervalSince(since) >= Self.quiet
    }
}
