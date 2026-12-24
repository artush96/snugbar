import Foundation

/// Everything the user can set up. There is always at least one layout.
public struct Configuration: Codable, Equatable, Sendable {
    /// 2 added the control pad, 3 its four edges.
    public static let currentVersion = 3
    public static let maxLayouts = 20
    public static let maxAppsPerLayout = 20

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
        dropRepeatedApps()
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

    /// The layout a hold opens: the front app's own, or else the one the settings ask for.
    public func startLayout(forApp bundleID: String?, lastUsed: UUID?) -> PadLayout {
        if let bundleID, let own = layout(linkedTo: bundleID) { return own }
        if settings.startLayout == .lastUsed, let index = index(of: lastUsed) { return layouts[index] }
        return layouts[0]
    }

    /// Only a control pad can be always on: a grid would leave no room for the normal trackpad.
    public var alwaysOnLayout: PadLayout? {
        layouts.first { $0.id == settings.alwaysOn && $0.style == .controls }
    }

    public func layout(linkedTo bundleID: String) -> PadLayout? {
        layouts.first { $0.apps.contains { $0.bundleID == bundleID } }
    }

    /// An app opens one layout only, so linking it here removes it from any other.
    public mutating func link(_ app: LinkedApp, to id: UUID) {
        guard let index = index(of: id), layouts[index].apps.count < Self.maxAppsPerLayout,
            !layouts[index].apps.contains(where: { $0.bundleID == app.bundleID })
        else { return }
        unlink(app.bundleID)
        layouts[index].apps.append(app)
    }

    public mutating func unlink(_ bundleID: String) {
        for index in layouts.indices { layouts[index].apps.removeAll { $0.bundleID == bundleID } }
    }

    public mutating func add(_ layout: PadLayout, after id: UUID? = nil) {
        guard canAddLayout, index(of: layout.id) == nil else { return }
        layouts.insert(layout, at: index(of: id).map { $0 + 1 } ?? layouts.count)
        dropRepeatedApps()
    }

    public func hasRoom(for count: Int) -> Bool { layouts.count + count <= Self.maxLayouts }

    /// Adds layouts from a file at the end. Apps already linked keep the layout the user chose.
    public mutating func addImported(_ imported: [PadLayout]) {
        guard hasRoom(for: imported.count) else { return }
        for layout in imported where index(of: layout.id) == nil {
            var layout = layout
            layout.apps.removeAll { self.layout(linkedTo: $0.bundleID) != nil }
            layouts.append(layout)
        }
        dropRepeatedApps()
        dropBrokenLinks()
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

    /// Puts one layout where another is now; the ones in between shift by one.
    public mutating func move(_ id: UUID, toPlaceOf target: UUID) {
        guard let from = index(of: id), let to = index(of: target), from != to else { return }
        layouts.insert(layouts.remove(at: from), at: to)
    }

    private mutating func dropRepeatedApps() {
        var seen = Set<String>()
        for index in layouts.indices {
            let unique = layouts[index].apps.filter { seen.insert($0.bundleID).inserted }
            layouts[index].apps = Array(unique.prefix(Self.maxAppsPerLayout))
        }
    }

    private mutating func dropBrokenLinks() {
        let ids = Set(layouts.map(\.id))
        for layout in layouts.indices {
            for zone in layouts[layout].zones.indices {
                if case .goToLayout(let id) = layouts[layout].zones[zone].action, !ids.contains(id) {
                    layouts[layout].setZone(zone, Zone(width: layouts[layout].zones[zone].width))
                }
            }
        }
    }
}
