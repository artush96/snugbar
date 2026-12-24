import Foundation

public struct Zone: Codable, Equatable, Sendable {
    public static let maxNameLength = 40

    /// Nil means "use the action's own name".
    public var name: String?
    /// SF Symbol name. Nil means "use the action's own icon".
    public var symbol: String?
    public var action: ZoneAction?
    /// Columns this zone would like to cover. `PadShape` decides how many it gets.
    public var width: Int

    public init(name: String? = nil, symbol: String? = nil, action: ZoneAction? = nil, width: Int = 1) {
        self.width = width
        self.name = name
        self.symbol = symbol
        self.action = action
    }

    /// An action this version doesn't know becomes an empty zone instead of losing the whole file.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? values.decode(String.self, forKey: .name)).map { String($0.prefix(Self.maxNameLength)) }
        symbol = try? values.decode(String.self, forKey: .symbol)
        action = try? values.decode(ZoneAction.self, forKey: .action)
        width = min(max((try? values.decode(Int.self, forKey: .width)) ?? 1, 1), PadGrid.maxColumns)
        if action?.isAllowed == false { action = nil }
    }
}

/// An app that opens a layout by itself when it is in front.
public struct LinkedApp: Codable, Equatable, Identifiable, Sendable {
    public let bundleID: String
    public let name: String
    public var id: String { bundleID }

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

public struct PadLayout: Codable, Equatable, Identifiable, Sendable {
    public enum Style: String, Codable, CaseIterable, Sendable {
        case grid, controls
    }

    public static let maxNameLength = 30
    /// Every layout stores this many zones, so a smaller grid hides zones without losing them.
    /// A control pad uses four for each edge.
    public static let capacity = 16

    public let id: UUID
    public var name: String
    public var style: Style
    /// Used by the grid style. Both styles keep their setup, so switching back loses nothing.
    public var grid: PadGrid
    /// Used by the controls style.
    public var controls: ControlPad
    public private(set) var zones: [Zone]
    /// Changed only through `Configuration`, which keeps each app on one layout.
    public internal(set) var apps: [LinkedApp]

    public init(
        id: UUID = UUID(), name: String, style: Style = .grid, grid: PadGrid = .large,
        controls: ControlPad = ControlPad(), zones: [Zone] = [], apps: [LinkedApp] = []
    ) {
        self.style = style
        self.controls = controls
        self.apps = apps
        self.id = id
        self.name = String(name.prefix(Self.maxNameLength))
        self.grid = PadGrid.choices.contains(grid) ? grid : .large
        self.zones = Array((zones + Array(repeating: Zone(), count: Self.capacity)).prefix(Self.capacity))
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try values.decode(UUID.self, forKey: .id),
            name: try values.decode(String.self, forKey: .name),
            style: (try? values.decode(Style.self, forKey: .style)) ?? .grid,
            grid: (try? values.decode(PadGrid.self, forKey: .grid)) ?? .large,
            controls: (try? values.decode(ControlPad.self, forKey: .controls)) ?? ControlPad(),
            zones: try values.decode([Zone].self, forKey: .zones),
            apps: (try? values.decode([LinkedApp].self, forKey: .apps)) ?? [])
    }

    /// The buttons of the grid, or of one edge of a control pad. Buttons on a side are always one column.
    public func shape(on edge: PadEdge? = nil) -> PadShape {
        guard let edge else {
            return PadShape(grid: grid, widths: zones.prefix(grid.zoneCount).map(\.width))
        }
        let count = controls[edge].buttons
        return PadShape(
            grid: edge.isHorizontal ? PadGrid(columns: count, rows: 1) : PadGrid(columns: 1, rows: count),
            widths: zones[edge.firstZone..<edge.firstZone + count].map(\.width))
    }

    public var surface: PadSurface {
        guard style == .controls else { return .grid(shape()) }
        var edges: [PadEdge: ControlPadShape.Content] = [:]
        for edge in PadEdge.allCases {
            switch controls[edge].kind {
            case .off: break
            case .slider: edges[edge] = .slider(controls[edge].slider)
            case .buttons: edges[edge] = .buttons(shape(on: edge))
            }
        }
        let skipping = PadEdge.allCases.filter { controls.skip(on: $0) > 0 }
        return .controls(ControlPadShape(edges: edges, skipping: Set(skipping)))
    }

    /// Whether any button shows a copy from the clipboard history.
    public var showsCopies: Bool { zones.contains { $0.action?.pastesCopy == true } }

    /// The edge a zone belongs to. Nil in a grid.
    public func edge(of index: Int) -> PadEdge? {
        style == .controls ? PadEdge(rawValue: index / PadEdge.maxButtons) ?? .top : nil
    }

    /// The visible zone at a place: itself, or the wider one hiding it. An edge without buttons has only its first.
    public func owner(of index: Int) -> Int {
        guard let edge = edge(of: index) else { return shape().owner(of: index) }
        guard controls[edge].kind == .buttons else { return edge.firstZone }
        return edge.firstZone + shape(on: edge).owner(of: index - edge.firstZone)
    }

    public func columns(of index: Int) -> Int {
        let edge = edge(of: index)
        let widths = shape(on: edge).widths
        let place = index - (edge?.firstZone ?? 0)
        return widths.indices.contains(place) ? widths[place] : 1
    }

    public func maxColumns(at index: Int) -> Int {
        let edge = edge(of: index)
        return shape(on: edge).maxWidth(at: index - (edge?.firstZone ?? 0))
    }

    /// The same layout under a new name, without its linked apps.
    public func copy(named name: String) -> PadLayout {
        PadLayout(name: name, style: style, grid: grid, controls: controls, zones: zones)
    }

    public mutating func setZone(_ index: Int, _ zone: Zone) {
        guard zones.indices.contains(index) else { return }
        zones[index] = zone
    }

    public mutating func swapZones(_ first: Int, _ second: Int) {
        guard zones.indices.contains(first), zones.indices.contains(second) else { return }
        zones.swapAt(first, second)
    }
}
