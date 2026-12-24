import Foundation

public enum HoldKey: String, Codable, CaseIterable, Sendable {
    case rightCommand, rightOption, leftControl, function
}

public enum PadPosition: String, Codable, CaseIterable, Sendable {
    case bottom, pointer, hidden
}

public enum PadSize: String, Codable, CaseIterable, Sendable {
    case small, medium, large
}

public enum StartLayout: String, Codable, CaseIterable, Sendable {
    case first, lastUsed
}

public enum PadEdge: CaseIterable, Sendable {
    case left, right
}

/// What sliding a finger up or down an edge changes.
public enum EdgeSlider: String, Codable, CaseIterable, Sendable {
    case off, volume, brightness

    /// The key that does one step up or down.
    public func key(up: Bool) -> MediaKey? {
        switch self {
        case .off: nil
        case .volume: up ? .volumeUp : .volumeDown
        case .brightness: up ? .brightnessUp : .brightnessDown
        }
    }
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
    public var position = PadPosition.bottom
    public var size = PadSize.medium
    public var startLayout = StartLayout.first
    public var tapFeedback = true
    public var swipe = SwipeSettings()
    public var leftEdge = EdgeSlider.off
    public var rightEdge = EdgeSlider.off

    public init() {}

    /// A missing or unknown value falls back to its default.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        holdKey = (try? values.decode(HoldKey.self, forKey: .holdKey)) ?? holdKey
        position = (try? values.decode(PadPosition.self, forKey: .position)) ?? position
        size = (try? values.decode(PadSize.self, forKey: .size)) ?? size
        startLayout = (try? values.decode(StartLayout.self, forKey: .startLayout)) ?? startLayout
        tapFeedback = (try? values.decode(Bool.self, forKey: .tapFeedback)) ?? tapFeedback
        swipe = (try? values.decode(SwipeSettings.self, forKey: .swipe)) ?? swipe
        alwaysOn = try? values.decode(UUID.self, forKey: .alwaysOn)
        leftEdge = (try? values.decode(EdgeSlider.self, forKey: .leftEdge)) ?? leftEdge
        rightEdge = (try? values.decode(EdgeSlider.self, forKey: .rightEdge)) ?? rightEdge
    }

    public func slider(on edge: PadEdge) -> EdgeSlider {
        edge == .left ? leftEdge : rightEdge
    }
}
