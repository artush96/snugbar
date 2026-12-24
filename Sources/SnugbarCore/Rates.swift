import Foundation

/// How long the processor did what, since the Mac started. The numbers start again at zero when they are full.
public struct ProcessorTicks: Equatable, Sendable {
    public let busy: [UInt32]
    public let idle: UInt32

    public init(busy: [UInt32], idle: UInt32) {
        self.busy = busy
        self.idle = idle
    }

    /// The busy share between two readings, or nil when no time passed.
    public func load(since earlier: ProcessorTicks) -> Double? {
        let work = zip(busy, earlier.busy).reduce(0.0) { $0 + Double($1.0 &- $1.1) }
        let total = work + Double(idle &- earlier.idle)
        return total > 0 ? work / total : nil
    }
}

/// Bytes per connection, since each one came up.
public struct NetworkBytes: Equatable, Sendable {
    public struct Count: Equatable, Sendable {
        public let received: UInt64
        public let sent: UInt64
        public init(received: UInt64, sent: UInt64) {
            self.received = received
            self.sent = sent
        }
    }

    public let counts: [String: Count]
    public init(_ counts: [String: Count]) { self.counts = counts }

    /// Bytes per second. A connection that is new or started again counts from the next reading.
    public func speed(since earlier: NetworkBytes, seconds: TimeInterval) -> (received: Double, sent: Double)?
    {
        guard seconds > 0 else { return nil }
        var received = 0.0
        var sent = 0.0
        for (name, now) in counts {
            guard let before = earlier.counts[name], now.received >= before.received, now.sent >= before.sent
            else { continue }
            received += Double(now.received - before.received)
            sent += Double(now.sent - before.sent)
        }
        return (received / seconds, sent / seconds)
    }
}

/// The last values, oldest first.
public struct History: Equatable, Sendable {
    public static let capacity = 90
    public private(set) var values: [Double] = []
    public init() {}
    public mutating func add(_ value: Double) {
        values.append(value)
        if values.count > Self.capacity { values.removeFirst() }
    }
}

public enum ShortNumber {
    /// At most four characters and a letter, so the menu bar doesn't jump: "0 K", "850 K", "1.2 M", "12 M".
    public static func speed(_ bytes: Double) -> String {
        let units = ["K", "M", "G"]
        var value = max(bytes, 0) / 1000
        var unit = 0
        while value >= 999.5, unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        let digits = unit > 0 && value < 9.95 ? 1 : 0
        return String(format: "%.\(digits)f \(units[unit])", value)
    }
}

public enum StatsAlert: Equatable, Sendable { case processor, disk, battery }

/// Tells once, and again only after things were fine in between.
public struct StatsAlertRules: Equatable, Sendable {
    static let busy = 0.9
    static let busyFor: TimeInterval = 5 * 60
    /// Bytes.
    static let fullBelow: Int64 = 10_000_000_000
    static let charged = 80

    private var busySince: Date?
    private var told: [Bool] = [false, false, false]

    public init() {}

    public mutating func update(
        load: Double?, free: Int64?, battery: Battery?, settings: StatsSettings, at now: Date
    ) -> [StatsAlert] {
        if let load, load >= Self.busy { busySince = busySince ?? now } else { busySince = nil }
        // A clock that was set back must not count.
        if let since = busySince, since > now { busySince = now }
        let isBusy = busySince.map { now.timeIntervalSince($0) >= Self.busyFor } ?? false
        let isFull = free.map { $0 < Self.fullBelow } ?? false
        let isCharged = battery.map { $0.isPluggedIn && $0.percent >= Self.charged } ?? false
        var alerts: [StatsAlert] = []
        let states = [
            (settings.tellsProcessor && isBusy, StatsAlert.processor),
            (settings.tellsDisk && isFull, .disk), (settings.tellsBattery && isCharged, .battery),
        ]
        for (index, (holds, alert)) in states.enumerated() {
            if holds, !told[index] { alerts.append(alert) }
            told[index] = holds
        }
        return alerts
    }

    /// After sleep, a high load from before says nothing.
    public mutating func pause() { busySince = nil }
}
