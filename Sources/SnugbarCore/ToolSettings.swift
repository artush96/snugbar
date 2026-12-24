import Foundation

public struct MicSettings: Codable, Equatable, Sendable {
    public var isOn = false
    /// Mutes or unmutes.
    public var shortcut: Shortcut?
    /// The other state for as long as it is held: talk while muted, or a cough while not.
    public var holdShortcut: Shortcut?
    public var showsMessage = true
    public var showsSign = true

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? isOn
        shortcut = values.shortcut(.shortcut)
        holdShortcut = values.shortcut(.holdShortcut)
        showsMessage = (try? values.decode(Bool.self, forKey: .showsMessage)) ?? showsMessage
        showsSign = (try? values.decode(Bool.self, forKey: .showsSign)) ?? showsSign
    }
}

public struct WatchSettings: Codable, Equatable, Sendable {
    public enum Tell: String, Codable, CaseIterable, Sendable { case newApps, always, never }
    /// Days.
    public static let ages = [7, 30, 90]

    public var isOn = false
    public var watchesMic = true
    public var watchesCamera = true
    public var tell = Tell.newApps
    public var maxAge = 30

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? isOn
        watchesMic = (try? values.decode(Bool.self, forKey: .watchesMic)) ?? watchesMic
        watchesCamera = (try? values.decode(Bool.self, forKey: .watchesCamera)) ?? watchesCamera
        tell = (try? values.decode(Tell.self, forKey: .tell)) ?? tell
        let age = (try? values.decode(Int.self, forKey: .maxAge)) ?? maxAge
        if Self.ages.contains(age) { maxAge = age }
    }
}

public struct MirrorSettings: Codable, Equatable, Sendable {
    public enum Shape: String, Codable, CaseIterable, Sendable { case rounded, circle }
    public enum Size: String, Codable, CaseIterable, Sendable { case small, medium, large }
    public static let never = 0
    /// Seconds.
    public static let closings = [never, 15, 30, 60]

    public var isOn = false
    /// Nil lets macOS choose.
    public var camera: String?
    public var isMirrored = true
    public var shape = Shape.rounded
    public var size = Size.medium
    public var closesAfter = 30
    public var shortcut: Shortcut?

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? isOn
        camera = try? values.decode(String.self, forKey: .camera)
        isMirrored = (try? values.decode(Bool.self, forKey: .isMirrored)) ?? isMirrored
        shape = (try? values.decode(Shape.self, forKey: .shape)) ?? shape
        size = (try? values.decode(Size.self, forKey: .size)) ?? size
        let seconds = (try? values.decode(Int.self, forKey: .closesAfter)) ?? closesAfter
        if Self.closings.contains(seconds) { closesAfter = seconds }
        shortcut = values.shortcut(.shortcut)
    }
}

public enum MouseButtonUse: String, Codable, CaseIterable, Sendable {
    case asMac, back, forward, missionControl, appWindows, showDesktop
}

public struct MouseSettings: Codable, Equatable, Sendable {
    public static let asMac = 0
    public static let lineCounts = [asMac, 1, 2, 3, 5, 8]

    public var isOn = false
    public var reverses = true
    public var reversesSideways = true
    /// For each click of the wheel. `asMac` keeps macOS' own acceleration.
    public var lines = asMac
    public var middle = MouseButtonUse.asMac
    public var fourth = MouseButtonUse.back
    public var fifth = MouseButtonUse.forward
    public var excludedApps: [LinkedApp] = []

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? isOn
        reverses = (try? values.decode(Bool.self, forKey: .reverses)) ?? reverses
        reversesSideways = (try? values.decode(Bool.self, forKey: .reversesSideways)) ?? reversesSideways
        let count = (try? values.decode(Int.self, forKey: .lines)) ?? lines
        if Self.lineCounts.contains(count) { lines = count }
        middle = (try? values.decode(MouseButtonUse.self, forKey: .middle)) ?? middle
        fourth = (try? values.decode(MouseButtonUse.self, forKey: .fourth)) ?? fourth
        fifth = (try? values.decode(MouseButtonUse.self, forKey: .fifth)) ?? fifth
        excludedApps = (try? values.decode([LinkedApp].self, forKey: .excludedApps)) ?? excludedApps
    }

    public mutating func exclude(_ app: LinkedApp) {
        if !excludedApps.contains(where: { $0.id == app.id }) { excludedApps.append(app) }
    }

    /// - Parameter button: as macOS counts them: 0 is left, 1 right, 2 the middle.
    public func use(of button: Int) -> MouseButtonUse {
        switch button {
        case 2: middle
        case 3: fourth
        case 4: fifth
        default: .asMac
        }
    }
}

extension KeyedDecodingContainer {
    /// Nil also for a key that is needed for typing.
    func shortcut(_ key: Key) -> Shortcut? {
        let recorded = try? decode(Shortcut.self, forKey: key)
        return recorded?.isSafeEverywhere == true ? recorded : nil
    }
}
