import Foundation

/// What Snugbar may ask its helper that runs with the rights of the system.
@objc public protocol LidHelping {
    /// The Mac doesn't sleep, also with the lid closed. It must be asked again within `LidRules.lease`.
    /// - Parameter isAtDesk: a closed lid is normal here, because a screen and the charger are connected.
    func hold(isAtDesk: Bool, reply: @escaping @Sendable (Bool) -> Void)
    func release(reply: @escaping @Sendable () -> Void)
}

public enum LidRules {
    public static let hours = [1, 2, 4, 8]
    /// Seconds. If Snugbar hangs or ends, the Mac may sleep again after this at the latest.
    public static let lease: TimeInterval = 180
    public static let renewal: TimeInterval = 60
    /// Seconds between two looks at the lid.
    public static let step: TimeInterval = 5
    /// Percent. macOS can't save the Mac from an empty battery meanwhile, so there is always a limit.
    public static let lowestBattery = 10

    /// - Parameters:
    ///   - closedFor: seconds with the lid closed, away from a desk. Nil while it is open.
    ///   - isWarm: hotter than usual. A closed Mac gets rid of heat badly.
    public static func mayHold(
        closedFor: TimeInterval?, hours: Int, battery: Battery?, limit: Int, isWarm: Bool
    ) -> Bool {
        if let battery, !battery.isPluggedIn, battery.percent < max(limit, lowestBattery) { return false }
        guard let closedFor else { return true }
        return !isWarm && closedFor < Double(hours) * 3600
    }

    /// Who may talk to whom: the same maker, and exactly this program.
    public static func requirement(program: String, team: String) -> String? {
        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-")
        guard !program.isEmpty, !team.isEmpty,
            (program + team).unicodeScalars.allSatisfy(allowed.contains)
        else { return nil }
        return "anchor apple generic and identifier \"\(program)\" "
            + "and certificate leaf[subject.OU] = \"\(team)\""
    }
}

/// The part of the helper that decides. It undoes only what it did itself.
public final class LidLock {
    public struct Mac {
        /// Whether sleep is off now, whoever did it.
        public var isSleepOff: () -> Bool
        public var setSleepOff: (Bool) -> Bool
        public var isLidClosed: () -> Bool
        public var sleepNow: () -> Void
        /// Stays on the disk, for the next start after a power cut.
        public var hasMark: () -> Bool
        public var setMark: (Bool) -> Bool

        public init(
            isSleepOff: @escaping () -> Bool, setSleepOff: @escaping (Bool) -> Bool,
            isLidClosed: @escaping () -> Bool, sleepNow: @escaping () -> Void,
            hasMark: @escaping () -> Bool, setMark: @escaping (Bool) -> Bool
        ) {
            self.isSleepOff = isSleepOff
            self.setSleepOff = setSleepOff
            self.isLidClosed = isLidClosed
            self.sleepNow = sleepNow
            self.hasMark = hasMark
            self.setMark = setMark
        }
    }

    private let mac: Mac
    private var end: TimeInterval?
    private var isAtDesk = false
    public var isHeld: Bool { end != nil }

    public init(_ mac: Mac) { self.mac = mac }

    /// After a crash or a power cut.
    public func cleanUp() {
        guard mac.hasMark(), !isHeld, mac.setSleepOff(false) else { return }
        _ = mac.setMark(false)
    }

    public func hold(isAtDesk: Bool, now: TimeInterval) -> Bool {
        self.isAtDesk = isAtDesk
        if !isHeld, !mac.isSleepOff() {
            // Without the way back it isn't turned off at all.
            guard mac.setMark(true) else { return false }
            guard mac.setSleepOff(true) else {
                _ = mac.setMark(false)
                return false
            }
        }
        end = now + LidRules.lease
        return true
    }

    public func release() {
        guard isHeld else { return }
        end = nil
        // Without a mark someone else had turned it off before.
        guard mac.hasMark() else { return }
        // The mark stays when it failed, so the next start tries again.
        guard mac.setSleepOff(false) else { return }
        _ = mac.setMark(false)
        // macOS sleeps when the lid is being closed, not when it already is.
        if !isAtDesk, mac.isLidClosed() { mac.sleepNow() }
    }

    public func check(now: TimeInterval) { if let end, now >= end { release() } }
}
