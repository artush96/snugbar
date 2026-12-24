/// A layout with a row of buttons on top, a slider on each side and a normal trackpad in the middle.
public struct ControlPad: Codable, Equatable, Sendable {
    public static let buttonChoices = [2, 3, 4]

    public var buttons = 3
    public var left = EdgeSlider.brightness
    public var right = EdgeSlider.volume

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let count = try? values.decode(Int.self, forKey: .buttons), Self.buttonChoices.contains(count) {
            buttons = count
        }
        left = (try? values.decode(EdgeSlider.self, forKey: .left)) ?? left
        right = (try? values.decode(EdgeSlider.self, forKey: .right)) ?? right
    }

    public func slider(on edge: PadEdge) -> EdgeSlider { edge == .left ? left : right }
}

/// Where the parts of a control pad are on the trackpad.
public struct ControlPadShape: Equatable, Sendable {
    public enum Part: Equatable, Sendable {
        case button(Int)
        case slider(PadEdge)
        case trackpad
    }

    /// Share of the trackpad's height for the buttons: about 17 mm.
    public static let topHeight = 0.2
    /// Share of the trackpad's width for each slider: about 13 mm.
    public static let sideWidth = 0.09

    public let buttons: PadShape
    public let sliders: Set<PadEdge>

    public init(buttons: PadShape, sliders: Set<PadEdge>) {
        self.buttons = buttons
        self.sliders = sliders
    }

    /// - Parameters:
    ///   - x: 0 (left) to 1 (right)
    ///   - y: 0 (bottom) to 1 (top)
    public func part(x: Double, y: Double) -> Part {
        if y >= 1 - Self.topHeight { return .button(buttons.zone(x: x, y: 1)) }
        if x <= Self.sideWidth, sliders.contains(.left) { return .slider(.left) }
        if x >= 1 - Self.sideWidth, sliders.contains(.right) { return .slider(.right) }
        return .trackpad
    }
}

/// What a finger can find on the trackpad.
public enum PadSurface: Equatable, Sendable {
    case grid(PadShape)
    case controls(ControlPadShape)
}
