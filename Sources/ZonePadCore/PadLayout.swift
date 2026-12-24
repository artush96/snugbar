public enum ZoneAction: Equatable, Sendable {
    case openApp(bundleID: String)
    case shortcut(Shortcut)
    case media(MediaKey)
}

public struct Shortcut: Equatable, Sendable {
    public struct Modifiers: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let command = Modifiers(rawValue: 1 << 0)
        public static let shift = Modifiers(rawValue: 1 << 1)
        public static let option = Modifiers(rawValue: 1 << 2)
        public static let control = Modifiers(rawValue: 1 << 3)
    }

    /// Virtual key code: the key's position on the keyboard, not its letter.
    public let keyCode: UInt16
    public let modifiers: Modifiers

    public init(keyCode: UInt16, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }
}

public enum MediaKey: CaseIterable, Sendable {
    case previous, playPause, next, volumeDown, volumeUp, mute
}

public struct Zone: Equatable, Sendable {
    public let name: String
    /// SF Symbol name.
    public let symbol: String
    public let action: ZoneAction

    public init(name: String, symbol: String, action: ZoneAction) {
        self.name = name
        self.symbol = symbol
        self.action = action
    }
}

public struct PadLayout: Equatable, Sendable {
    public let grid: PadGrid
    public let zones: [Zone]

    /// Nil when the number of zones does not match the grid.
    public init?(grid: PadGrid, zones: [Zone]) {
        guard zones.count == grid.zoneCount else { return nil }
        self.grid = grid
        self.zones = zones
    }
}
