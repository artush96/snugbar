import Foundation

public struct Zone: Codable, Equatable, Sendable {
    public static let maxNameLength = 40

    /// Nil means "use the action's own name".
    public var name: String?
    /// SF Symbol name. Nil means "use the action's own icon".
    public var symbol: String?
    public var action: ZoneAction?

    public init(name: String? = nil, symbol: String? = nil, action: ZoneAction? = nil) {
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
        if case .openLink(let url) = action, !WebLink.isAllowed(url) { action = nil }
    }
}

public struct PadLayout: Codable, Equatable, Identifiable, Sendable {
    public static let maxNameLength = 30
    /// Every layout stores this many zones, so a smaller grid hides zones without losing them.
    public static let capacity = 12

    public let id: UUID
    public var name: String
    public var grid: PadGrid
    public private(set) var zones: [Zone]

    public init(id: UUID = UUID(), name: String, grid: PadGrid = .large, zones: [Zone] = []) {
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
            grid: (try? values.decode(PadGrid.self, forKey: .grid)) ?? .large,
            zones: try values.decode([Zone].self, forKey: .zones))
    }

    public var visibleZones: ArraySlice<Zone> { zones.prefix(grid.zoneCount) }

    public mutating func setZone(_ index: Int, _ zone: Zone) {
        guard zones.indices.contains(index) else { return }
        zones[index] = zone
    }

    public mutating func swapZones(_ first: Int, _ second: Int) {
        guard zones.indices.contains(first), zones.indices.contains(second) else { return }
        zones.swapAt(first, second)
    }
}
