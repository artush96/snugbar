import Foundation

public enum WatchedDevice: String, Codable, Sendable { case mic, camera }

/// One program that uses the microphone or a camera right now.
public struct DeviceUser: Codable, Hashable, Sendable {
    public let device: WatchedDevice
    /// Bundle ID, or the name of a program without one. Nil when macOS doesn't tell.
    public let app: String?
    public let name: String?
    /// False when it is only the app that was in front.
    public let isCertain: Bool

    public init(device: WatchedDevice, app: String?, name: String?, isCertain: Bool) {
        self.device = device
        self.app = app
        self.name = name
        self.isCertain = isCertain
    }
}

public struct DeviceUse: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let user: DeviceUser
    public let start: Date
    /// Nil while it goes on, and for ever when Snugbar was forced to quit meanwhile.
    public internal(set) var end: Date?
    /// The screen was locked, or nobody had touched the Mac for a while.
    public let wasAway: Bool
}

/// Who used the microphone and the camera, newest first.
public struct UseLog: Codable, Equatable, Sendable {
    public static let capacity = 500
    /// Apps let go of a device for a moment when they change something.
    static let shortestGap: TimeInterval = 2

    public private(set) var uses: [DeviceUse] = []
    public private(set) var running: Set<UUID> = []

    private enum CodingKeys: CodingKey { case uses }

    public init() {}

    /// - Returns: the uses that began, and whether that app is in the list for the first time.
    public mutating func update(
        _ users: Set<DeviceUser>, at now: Date, isAway: Bool
    ) -> [(use: DeviceUse, isNew: Bool)] {
        for index in uses.indices where running.contains(uses[index].id) {
            guard !users.contains(uses[index].user) else { continue }
            uses[index].end = max(now, uses[index].start)
            running.remove(uses[index].id)
        }
        let known = Set(uses.filter { running.contains($0.id) }.map(\.user))
        var begun: [(DeviceUse, Bool)] = []
        for user in users.subtracting(known) {
            let last = uses.firstIndex { $0.user == user }
            if let last, let end = uses[last].end, now >= end, now.timeIntervalSince(end) < Self.shortestGap {
                uses[last].end = nil
                running.insert(uses[last].id)
                continue
            }
            let use = DeviceUse(id: UUID(), user: user, start: now, end: nil, wasAway: isAway)
            begun.append((use, last == nil))
            uses.insert(use, at: 0)
            running.insert(use.id)
        }
        if uses.count > Self.capacity {
            running.subtract(uses[Self.capacity...].map(\.id))
            uses.removeLast(uses.count - Self.capacity)
        }
        return begun
    }

    public mutating func trim(days: Int, now: Date) {
        let oldest = now.addingTimeInterval(-Double(days) * 86_400)
        uses.removeAll { $0.start < oldest && !running.contains($0.id) }
    }

    /// What is going on now stays.
    public mutating func clear() { uses.removeAll { !running.contains($0.id) } }
}
