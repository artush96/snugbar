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
    public static let capacity = 12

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

    /// The buttons: the whole grid, or the top row of a control pad.
    public var shape: PadShape {
        let grid = style == .grid ? grid : PadGrid(columns: controls.buttons, rows: 1)
        return PadShape(grid: grid, widths: zones.prefix(grid.zoneCount).map(\.width))
    }

    public var surface: PadSurface {
        guard style == .controls else { return .grid(shape) }
        let sliders = PadEdge.allCases.filter { controls.slider(on: $0) != .off }
        return .controls(ControlPadShape(buttons: shape, sliders: Set(sliders)))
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
