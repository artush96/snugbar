import Foundation

public struct KeysSettings: Codable, Equatable, Sendable {
    public enum Spot: String, Codable, CaseIterable, Sendable {
        case topLeft, top, topRight, bottomLeft, bottom, bottomRight
    }
    public enum Size: String, Codable, CaseIterable, Sendable { case small, medium, large }
    /// Seconds.
    public static let stays = [1.0, 1.5, 3.0, 5.0]
    /// Minutes. There is no "never": a forgotten key display is the worst that can happen here.
    public static let limits = [15, 60, 240]

    public var isOn = false
    /// False shows only shortcuts, so typed text never appears by accident.
    public var showsAll = false
    public var showsClicks = false
    public var showsZones = false
    public var spot = Spot.bottom
    public var size = Size.medium
    public var staysFor = 1.5
    public var turnsOffAfter = 60
    public var shortcut: Shortcut?
    public var recordsAll = false
    public var showsWhileRecording = true
    /// Where the file of recorded keys is.
    public var folder: String?

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? isOn
        showsAll = (try? values.decode(Bool.self, forKey: .showsAll)) ?? showsAll
        showsClicks = (try? values.decode(Bool.self, forKey: .showsClicks)) ?? showsClicks
        showsZones = (try? values.decode(Bool.self, forKey: .showsZones)) ?? showsZones
        spot = (try? values.decode(Spot.self, forKey: .spot)) ?? spot
        size = (try? values.decode(Size.self, forKey: .size)) ?? size
        staysFor = values.one(of: Self.stays, .staysFor) ?? staysFor
        turnsOffAfter = values.one(of: Self.limits, .turnsOffAfter) ?? turnsOffAfter
        shortcut = values.shortcut(.shortcut)
        recordsAll = (try? values.decode(Bool.self, forKey: .recordsAll)) ?? recordsAll
        showsWhileRecording =
            (try? values.decode(Bool.self, forKey: .showsWhileRecording)) ?? showsWhileRecording
        folder = try? values.decode(String.self, forKey: .folder)
    }
}

public struct UninstallerSettings: Codable, Equatable, Sendable {
    public var isOn = false
    /// Offers the files of an app that was deleted elsewhere.
    public var notices = true
    public var excludedApps: [LinkedApp] = []

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? isOn
        notices = (try? values.decode(Bool.self, forKey: .notices)) ?? notices
        excludedApps = (try? values.decode([LinkedApp].self, forKey: .excludedApps)) ?? excludedApps
    }

    public mutating func exclude(_ app: LinkedApp) {
        if !excludedApps.contains(where: { $0.id == app.id }) { excludedApps.append(app) }
    }
}

public struct CleanerSettings: Codable, Equatable, Sendable {
    public static let never = 0
    /// Megabytes.
    public static let sizes = [100, 500, 1000, 5000]
    /// Days.
    public static let ages = [30, 90, 180]
    /// Gigabytes.
    public static let limits = [never, 10, 20, 50, 100]

    public var isOn = false
    /// The user's own files are looked through only when asked for: macOS asks for each of those folders.
    public var kinds: Set<CleanKind> = Set(CleanKind.allCases.filter { $0.group != .ownFiles })
    public var projectFolders: [String] = []
    public var largeFrom = 500
    public var oldAfter = 90
    public var remindsBelow = 20
    /// Folders never to touch.
    public var excluded: [String] = []
    /// Nothing is chosen in advance before the user has seen one result.
    public var hasLooked = false

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? isOn
        if let names = try? values.decode([String].self, forKey: .kinds) {
            kinds = Set(names.compactMap(CleanKind.init))
        }
        projectFolders = (try? values.decode([String].self, forKey: .projectFolders)) ?? projectFolders
        largeFrom = values.one(of: Self.sizes, .largeFrom) ?? largeFrom
        oldAfter = values.one(of: Self.ages, .oldAfter) ?? oldAfter
        remindsBelow = values.one(of: Self.limits, .remindsBelow) ?? remindsBelow
        excluded = (try? values.decode([String].self, forKey: .excluded)) ?? excluded
        hasLooked = (try? values.decode(Bool.self, forKey: .hasLooked)) ?? hasLooked
    }
}

public enum StatKind: String, Codable, CaseIterable, Sendable {
    case processor, memory, network, disk, battery
}

public struct StatsSettings: Codable, Equatable, Sendable {
    public enum Look: String, Codable, CaseIterable, Sendable { case number, graph, both }
    /// Seconds.
    public static let intervals = [1, 2, 5]

    public var isOn = false
    public var shown: Set<StatKind> = [.processor, .memory, .network]
    public var look = Look.number
    /// macOS needs far more time to show new numbers in the menu bar than we need to read them, so not too often.
    public var interval = 5
    public var tellsProcessor = false
    public var tellsDisk = false
    public var tellsBattery = false

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? isOn
        if let names = try? values.decode([String].self, forKey: .shown) {
            shown = Set(names.compactMap(StatKind.init))
        }
        look = (try? values.decode(Look.self, forKey: .look)) ?? look
        interval = values.one(of: Self.intervals, .interval) ?? interval
        tellsProcessor = (try? values.decode(Bool.self, forKey: .tellsProcessor)) ?? tellsProcessor
        tellsDisk = (try? values.decode(Bool.self, forKey: .tellsDisk)) ?? tellsDisk
        tellsBattery = (try? values.decode(Bool.self, forKey: .tellsBattery)) ?? tellsBattery
    }

    public var hasAlerts: Bool { tellsProcessor || tellsDisk || tellsBattery }
}

public struct BackgroundSettings: Codable, Equatable, Sendable {
    public var isOn = false
    public var tellsNew = true
    public var showsApple = false
    public var showsTechnicalNames = false

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? isOn
        tellsNew = (try? values.decode(Bool.self, forKey: .tellsNew)) ?? tellsNew
        showsApple = (try? values.decode(Bool.self, forKey: .showsApple)) ?? showsApple
        showsTechnicalNames =
            (try? values.decode(Bool.self, forKey: .showsTechnicalNames)) ?? showsTechnicalNames
    }
}

extension KeyedDecodingContainer {
    /// Nil for a value that the settings never offer.
    fileprivate func one<Value: Decodable & Equatable>(of values: [Value], _ key: Key) -> Value? {
        guard let value = try? decode(Value.self, forKey: key), values.contains(value) else { return nil }
        return value
    }
}
