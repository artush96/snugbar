import Foundation

public enum HoldKey: String, Codable, CaseIterable, Sendable {
    case rightCommand, rightOption, leftControl, function
}

/// How much of the pad is on screen.
public enum PadLook: String, Codable, CaseIterable, Sendable {
    /// The whole layout.
    case full
    /// Only the button or slider in use.
    case touched
    case nothing
}

public enum PadPosition: String, Codable, CaseIterable, Sendable {
    case bottom, pointer
}

public enum PadSize: String, Codable, CaseIterable, Sendable {
    case small, medium, large
}

public enum StartLayout: String, Codable, CaseIterable, Sendable {
    case first, lastUsed
}

/// What Snugbar looks like in the menu bar.
public enum MenuIcon: String, Codable, CaseIterable, Sendable {
    case grid, touch, clipboard, squares, command
}

/// What sliding a finger along an edge changes. Up and right mean more.
public enum EdgeSlider: String, Codable, CaseIterable, Sendable {
    case off, brightness, keyboard, volume, media

    public static let functions = allCases.filter { $0 != .off }

    /// The key that does one step up or down. Media has no such key.
    public func key(up: Bool) -> MediaKey? {
        switch self {
        case .off, .media: nil
        case .volume: up ? .volumeUp : .volumeDown
        case .brightness: up ? .brightnessUp : .brightnessDown
        case .keyboard: up ? .keyboardUp : .keyboardDown
        }
    }

    /// How far a finger moves for one step, as a share of the edge. macOS has 16 steps for its levels.
    var step: Double { self == .media ? 0.005 : 0.05 }
}

public enum SwipeDirection: CaseIterable, Sendable {
    case left, right, up, down
}

public struct SwipeSettings: Codable, Equatable, Sendable {
    public enum Axis: String, Codable, CaseIterable, Sendable {
        case both, horizontal, vertical, off
    }

    public var axis = Axis.both
    public var isReversed = false
    public var loops = true

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        axis = (try? values.decode(Axis.self, forKey: .axis)) ?? axis
        isReversed = (try? values.decode(Bool.self, forKey: .isReversed)) ?? isReversed
        loops = (try? values.decode(Bool.self, forKey: .loops)) ?? loops
    }

    /// Fingers moving left or up bring in the next layout, like turning a page.
    /// - Returns: 1 for next, -1 for previous, nil when this direction is not used.
    public func step(for direction: SwipeDirection) -> Int? {
        let isHorizontal = direction == .left || direction == .right
        switch axis {
        case .off: return nil
        case .horizontal where !isHorizontal: return nil
        case .vertical where isHorizontal: return nil
        default: break
        }
        let step = direction == .left || direction == .up ? 1 : -1
        return isReversed ? -step : step
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    /// The layout that works without the key. See `Configuration.alwaysOnLayout`.
    public var alwaysOn: UUID?
    public var holdKey = HoldKey.rightCommand
    public var look = PadLook.full
    public var position = PadPosition.bottom
    public var size = PadSize.medium
    public var startLayout = StartLayout.first
    public var tapFeedback = true
    public var swipe = SwipeSettings()
    public var leftEdge = EdgeSlider.off
    public var rightEdge = EdgeSlider.off
    public var menuIcon = MenuIcon.grid
    /// Asks GitHub once a day. The only thing that uses the internet by itself.
    public var looksForUpdates = false
    /// Tools with an icon of their own in the menu bar. The others are in the menu of Snugbar.
    public var ownIcons: Set<ToolID> = []
    public var toolLook = ToolLook.apps
    public var clipboard = ClipboardSettings()
    public var awake = AwakeSettings()
    public var mic = MicSettings()
    public var watch = WatchSettings()
    public var mirror = MirrorSettings()
    public var mouse = MouseSettings()
    public var keys = KeysSettings()
    public var uninstaller = UninstallerSettings()
    public var cleaner = CleanerSettings()
    public var stats = StatsSettings()
    public var background = BackgroundSettings()
    public var archives = ArchiveSettings()
    public var rules = RulesSettings()
    public var torrents = TorrentSettings()
    public var notch = NotchSettings()
    public var dock = DockSettings()

    public init() {}

    /// A missing or unknown value falls back to its default.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        holdKey = (try? values.decode(HoldKey.self, forKey: .holdKey)) ?? holdKey
        position = (try? values.decode(PadPosition.self, forKey: .position)) ?? position
        // Hiding the pad used to be a position.
        let wasHidden = (try? values.decode(String.self, forKey: .position)) == "hidden"
        look = (try? values.decode(PadLook.self, forKey: .look)) ?? (wasHidden ? .nothing : look)
        size = (try? values.decode(PadSize.self, forKey: .size)) ?? size
        startLayout = (try? values.decode(StartLayout.self, forKey: .startLayout)) ?? startLayout
        tapFeedback = (try? values.decode(Bool.self, forKey: .tapFeedback)) ?? tapFeedback
        swipe = (try? values.decode(SwipeSettings.self, forKey: .swipe)) ?? swipe
        alwaysOn = try? values.decode(UUID.self, forKey: .alwaysOn)
        leftEdge = (try? values.decode(EdgeSlider.self, forKey: .leftEdge)) ?? leftEdge
        rightEdge = (try? values.decode(EdgeSlider.self, forKey: .rightEdge)) ?? rightEdge
        menuIcon = (try? values.decode(MenuIcon.self, forKey: .menuIcon)) ?? menuIcon
        looksForUpdates = (try? values.decode(Bool.self, forKey: .looksForUpdates)) ?? looksForUpdates
        let icons = (try? values.decode([String].self, forKey: .ownIcons)) ?? []
        ownIcons = Set(icons.compactMap(ToolID.init)).intersection(ToolID.withOwnIcon)
        toolLook = (try? values.decode(ToolLook.self, forKey: .toolLook)) ?? toolLook
        clipboard = (try? values.decode(ClipboardSettings.self, forKey: .clipboard)) ?? clipboard
        awake = (try? values.decode(AwakeSettings.self, forKey: .awake)) ?? awake
        mic = (try? values.decode(MicSettings.self, forKey: .mic)) ?? mic
        watch = (try? values.decode(WatchSettings.self, forKey: .watch)) ?? watch
        mirror = (try? values.decode(MirrorSettings.self, forKey: .mirror)) ?? mirror
        mouse = (try? values.decode(MouseSettings.self, forKey: .mouse)) ?? mouse
        keys = (try? values.decode(KeysSettings.self, forKey: .keys)) ?? keys
        uninstaller = (try? values.decode(UninstallerSettings.self, forKey: .uninstaller)) ?? uninstaller
        cleaner = (try? values.decode(CleanerSettings.self, forKey: .cleaner)) ?? cleaner
        stats = (try? values.decode(StatsSettings.self, forKey: .stats)) ?? stats
        background = (try? values.decode(BackgroundSettings.self, forKey: .background)) ?? background
        archives = (try? values.decode(ArchiveSettings.self, forKey: .archives)) ?? archives
        rules = (try? values.decode(RulesSettings.self, forKey: .rules)) ?? rules
        torrents = (try? values.decode(TorrentSettings.self, forKey: .torrents)) ?? torrents
        notch = (try? values.decode(NotchSettings.self, forKey: .notch)) ?? notch
        dock = (try? values.decode(DockSettings.self, forKey: .dock)) ?? dock
    }

    /// The sliders of a grid. A control pad brings its own.
    public func slider(on edge: PadEdge) -> EdgeSlider {
        switch edge {
        case .left: leftEdge
        case .right: rightEdge
        case .top, .bottom: .off
        }
    }
}
