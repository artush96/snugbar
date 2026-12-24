/// The four places around the trackpad area of a control pad.
public enum PadEdge: Int, CaseIterable, Sendable {
    case top, bottom, left, right

    public static let maxButtons = 4

    public var isHorizontal: Bool { self == .top || self == .bottom }
    /// A layout stores its zones in one list. Each edge owns the next four.
    public var firstZone: Int { rawValue * Self.maxButtons }
}

/// What one edge of a control pad does. The unused choice is kept, so switching back loses nothing.
public struct EdgePart: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case off, slider, buttons
    }

    public var kind: Kind
    public var slider: EdgeSlider
    /// How many buttons, from 1 to `PadEdge.maxButtons`.
    public var buttons: Int
    /// Seconds that a tap at the ends of a media slider goes back or forward. 0 is off.
    public var skip: Int

    public static let skips = [0, 5, 10]

    public init(_ kind: Kind, slider: EdgeSlider = .volume, buttons: Int = 3, skip: Int = 0) {
        self.kind = kind
        self.slider = slider == .off ? .volume : slider
        self.buttons = min(max(buttons, 1), PadEdge.maxButtons)
        self.skip = Self.skips.contains(skip) ? skip : 0
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            try values.decode(Kind.self, forKey: .kind),
            slider: (try? values.decode(EdgeSlider.self, forKey: .slider)) ?? .volume,
            buttons: (try? values.decode(Int.self, forKey: .buttons)) ?? 3,
            skip: (try? values.decode(Int.self, forKey: .skip)) ?? 0)
    }
}

/// A layout with sliders or buttons around a normal trackpad.
public struct ControlPad: Codable, Equatable, Sendable {
    private var top = EdgePart(.buttons)
    private var bottom = EdgePart(.off, slider: .media)
    private var left = EdgePart(.slider, slider: .brightness)
    private var right = EdgePart(.slider, slider: .volume)

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        for (edge, key) in [
            (PadEdge.top, CodingKeys.top), (.bottom, .bottom), (.left, .left), (.right, .right),
        ] {
            if let part = try? values.decode(EdgePart.self, forKey: key) {
                self[edge] = part
            } else if let slider = try? values.decode(EdgeSlider.self, forKey: key) {
                // Version 2 had a slider or nothing on each side.
                self[edge] = slider == .off ? EdgePart(.off) : EdgePart(.slider, slider: slider)
            }
        }
        // Version 2 always had buttons on top.
        let old = try decoder.container(keyedBy: OldKeys.self)
        if let count = try? old.decode(Int.self, forKey: .buttons) {
            top = EdgePart(.buttons, buttons: count)
        }
    }

    private enum OldKeys: String, CodingKey { case buttons }

    public subscript(edge: PadEdge) -> EdgePart {
        get {
            switch edge {
            case .top: top
            case .bottom: bottom
            case .left: left
            case .right: right
            }
        }
        set {
            switch edge {
            case .top: top = newValue
            case .bottom: bottom = newValue
            case .left: left = newValue
            case .right: right = newValue
            }
        }
    }

    public func slider(on edge: PadEdge) -> EdgeSlider {
        self[edge].kind == .slider ? self[edge].slider : .off
    }

    /// Seconds for the skip buttons at the ends of a media slider, or 0 without them.
    public func skip(on edge: PadEdge) -> Int {
        slider(on: edge) == .media ? self[edge].skip : 0
    }
}

/// Where the parts of a control pad are on the trackpad. The top and bottom reach from side to side.
public struct ControlPadShape: Equatable, Sendable {
    public enum Part: Equatable, Sendable {
        case button(Int)
        case slider(PadEdge)
        case trackpad
    }

    public enum Content: Equatable, Sendable {
        case slider(EdgeSlider)
        case buttons(PadShape)
    }

    public let edges: [PadEdge: Content]
    /// The sliders with a skip button at each end.
    public let skipping: Set<PadEdge>

    public init(edges: [PadEdge: Content], skipping: Set<PadEdge> = []) {
        self.edges = edges
        self.skipping = skipping
    }

    /// How far an edge reaches in, as a share of the height for top and bottom and of the width for the sides.
    /// That is 12 to 20 mm: enough for a fingertip.
    public static func thickness(of edge: PadEdge, _ kind: EdgePart.Kind) -> Double {
        switch kind {
        case .off: 0
        case .slider: edge.isHorizontal ? 0.14 : 0.09
        case .buttons: edge.isHorizontal ? 0.2 : 0.14
        }
    }

    private func thickness(of edge: PadEdge) -> Double {
        switch edges[edge] {
        case nil: 0
        case .slider: Self.thickness(of: edge, .slider)
        case .buttons: Self.thickness(of: edge, .buttons)
        }
    }

    /// How much of a slider one skip button takes: about 20 mm at the top and bottom, 12 mm or more at the sides.
    public static func skipLength(on edge: PadEdge) -> Double { edge.isHorizontal ? 0.14 : 0.22 }

    /// Whether a finger on a slider is on its forward (true) or back (false) button.
    func skip(on edge: PadEdge, x: Double, y: Double) -> Bool? {
        guard skipping.contains(edge) else { return nil }
        let bottom = thickness(of: .bottom)
        let place = edge.isHorizontal ? x : (y - bottom) / (1 - thickness(of: .top) - bottom)
        let length = Self.skipLength(on: edge)
        return place <= length ? false : place >= 1 - length ? true : nil
    }

    /// - Parameters:
    ///   - x: 0 (left) to 1 (right)
    ///   - y: 0 (bottom) to 1 (top)
    public func part(x: Double, y: Double) -> Part {
        let bottom = thickness(of: .bottom)
        let top = 1 - thickness(of: .top)
        if y >= top, edges[.top] != nil { return part(on: .top, across: x, up: 1) }
        if y <= bottom, edges[.bottom] != nil { return part(on: .bottom, across: x, up: 0) }
        let up = (y - bottom) / (top - bottom)
        if x <= thickness(of: .left), edges[.left] != nil { return part(on: .left, across: 0, up: up) }
        if x >= 1 - thickness(of: .right), edges[.right] != nil {
            return part(on: .right, across: 0, up: up)
        }
        return .trackpad
    }

    private func part(on edge: PadEdge, across: Double, up: Double) -> Part {
        guard case .buttons(let shape) = edges[edge] else { return .slider(edge) }
        return .button(edge.firstZone + shape.zone(x: across, y: up))
    }
}

/// What a finger can find on the trackpad.
public enum PadSurface: Equatable, Sendable {
    case grid(PadShape)
    case controls(ControlPadShape)
}
