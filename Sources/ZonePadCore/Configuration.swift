import Foundation

/// Everything the user can set up. There is always at least one layout.
public struct Configuration: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let maxLayouts = 20

    public enum Invalid: Error, Equatable {
        case newerVersion
        case noLayouts
    }

    public private(set) var version = Self.currentVersion
    public private(set) var layouts: [PadLayout]
    public var settings: AppSettings

    public init(layouts: [PadLayout], settings: AppSettings = AppSettings()) throws(Invalid) {
        var seen = Set<UUID>()
        let unique = layouts.filter { seen.insert($0.id).inserted }
        guard !unique.isEmpty else { throw .noLayouts }
        self.layouts = Array(unique.prefix(Self.maxLayouts))
        self.settings = settings
        dropBrokenLinks()
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard try values.decode(Int.self, forKey: .version) <= Self.currentVersion else {
            throw Invalid.newerVersion
        }
        try self.init(
            layouts: try values.decode([PadLayout].self, forKey: .layouts),
            settings: (try? values.decode(AppSettings.self, forKey: .settings)) ?? AppSettings())
    }

    public var canAddLayout: Bool { layouts.count < Self.maxLayouts }
    public var canDeleteLayout: Bool { layouts.count > 1 }

    public func index(of id: UUID?) -> Int? {
        layouts.firstIndex { $0.id == id }
    }

    /// The layout `step` places away, or nil when there is nowhere to go.
    public func layout(from id: UUID?, step: Int) -> PadLayout? {
        guard let index = index(of: id), layouts.count > 1 else { return nil }
        let target = index + step
        if layouts.indices.contains(target) { return layouts[target] }
        guard settings.swipe.loops else { return nil }
        return layouts[((target % layouts.count) + layouts.count) % layouts.count]
    }

    public mutating func add(_ layout: PadLayout, after id: UUID? = nil) {
        guard canAddLayout, index(of: layout.id) == nil else { return }
        layouts.insert(layout, at: index(of: id).map { $0 + 1 } ?? layouts.count)
    }

    public mutating func update(_ id: UUID, _ change: (inout PadLayout) -> Void) {
        guard let index = index(of: id) else { return }
        change(&layouts[index])
        layouts[index].name = String(layouts[index].name.prefix(PadLayout.maxNameLength))
    }

    /// Also empties the zones that jumped to the deleted layout.
    public mutating func delete(_ id: UUID) {
        guard canDeleteLayout, let index = index(of: id) else { return }
        layouts.remove(at: index)
        dropBrokenLinks()
    }

    /// Moves layouts the way a reorderable list reports it: `destination` is counted before removal.
    public mutating func move(from source: IndexSet, to destination: Int) {
        let valid = source.filter { layouts.indices.contains($0) }
        let moving = valid.map { layouts[$0] }
        let target = min(max(destination, 0), layouts.count) - valid.filter { $0 < destination }.count
        for index in valid.sorted(by: >) { layouts.remove(at: index) }
        layouts.insert(contentsOf: moving, at: target)
    }

    private mutating func dropBrokenLinks() {
        let ids = Set(layouts.map(\.id))
        for layout in layouts.indices {
            for zone in layouts[layout].zones.indices {
                if case .goToLayout(let id) = layouts[layout].zones[zone].action, !ids.contains(id) {
                    layouts[layout].setZone(zone, Zone())
                }
            }
        }
    }
}
