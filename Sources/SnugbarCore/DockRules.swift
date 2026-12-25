import CoreGraphics
import Foundation

/// Something the user keeps in the Dock.
public struct DockItem: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case app, folder, space }

    public var kind: Kind
    public var path: String
    public var bundleID: String?

    public init(_ kind: Kind, path: String = "", bundleID: String? = nil) {
        self.kind = kind
        self.path = path
        self.bundleID = bundleID
    }

    /// Two spaces are never the same one, but they can stand in for each other.
    public func isSame(as other: DockItem) -> Bool {
        guard kind == other.kind, kind != .space else { return false }
        if let bundleID, let otherID = other.bundleID { return bundleID == otherID }
        return path == other.path
    }

    /// From what Apple's Dock keeps. Unknown things are left out.
    public static func imported(apps: [[String: Any]], others: [[String: Any]]) -> [DockItem] {
        (apps + others).compactMap { entry in
            let type = entry["tile-type"] as? String
            if type?.hasSuffix("spacer-tile") == true { return DockItem(.space) }
            guard let data = entry["tile-data"] as? [String: Any],
                let text = (data["file-data"] as? [String: Any])?["_CFURLString"] as? String,
                let url = URL(string: text), url.isFileURL
            else { return nil }
            var path = url.path(percentEncoded: false)
            while path.count > 1, path.hasSuffix("/") { path.removeLast() }
            switch type {
            case "file-tile" where path.hasSuffix(".app"):
                return DockItem(.app, path: path, bundleID: data["bundle-identifier"] as? String)
            case "directory-tile": return DockItem(.folder, path: path)
            default: return nil
            }
        }
    }
}

public enum DockWidget: String, Codable, CaseIterable, Sendable {
    case clock, battery, activity, timer, awake, microphone, mirror

    /// The tool that does the work. Without it the widget isn't shown.
    public var tool: ToolID? {
        switch self {
        case .clock, .battery, .timer: nil
        case .activity: .stats
        case .awake: .keepAwake
        case .microphone: .micMute
        case .mirror: .mirror
        }
    }
    /// As wide as so many icons.
    public var width: CGFloat {
        switch self {
        case .clock, .activity: 1.9
        case .battery, .timer: 1.4
        case .awake, .microphone, .mirror: 1
        }
    }
}

public enum DockHiding: String, Codable, CaseIterable, Sendable {
    /// Goes away while a window needs its place.
    case smart
    case never
    /// Only while the pointer is at the edge.
    case always

    public func isShown(isCovered: Bool, isWanted: Bool) -> Bool {
        isWanted || self == .never || (self == .smart && !isCovered)
    }
}

public enum DockHover: String, Codable, CaseIterable, Sendable { case rise, grow, none }

public struct DockSettings: Codable, Equatable, Sendable {
    public static let sizes: ClosedRange<Double> = 32...88

    public var isOn = false
    public var hidesAppleDock = false
    /// Nil until the Dock of the Mac was read for the first time.
    public var items: [DockItem]?
    public var widgets: [DockWidget] = [.clock, .battery, .activity, .awake, .microphone]
    public var size = 54.0
    public var hover = DockHover.rise
    public var hiding = DockHiding.smart
    public var showsBadges = true

    public init() {}

    private struct Lenient: Decodable {
        let item: DockItem?
        init(from decoder: any Decoder) throws { item = try? DockItem(from: decoder) }
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? isOn
        hidesAppleDock = (try? values.decode(Bool.self, forKey: .hidesAppleDock)) ?? hidesAppleDock
        items = (try? values.decode([Lenient].self, forKey: .items))?.compactMap(\.item)
        if let names = try? values.decode([String].self, forKey: .widgets) {
            var seen: Set<DockWidget> = []
            widgets = names.compactMap(DockWidget.init).filter { seen.insert($0).inserted }
        }
        if let size = try? values.decode(Double.self, forKey: .size), size.isFinite {
            self.size = min(max(size, Self.sizes.lowerBound), Self.sizes.upperBound)
        }
        hover = (try? values.decode(DockHover.self, forKey: .hover)) ?? hover
        hiding = (try? values.decode(DockHiding.self, forKey: .hiding)) ?? hiding
        showsBadges = (try? values.decode(Bool.self, forKey: .showsBadges)) ?? showsBadges
    }
}

/// One thing drawn in the Dock.
public struct DockTile: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case app, folder, trash, space, line
        case widget(DockWidget)
    }

    public let id: String
    public let kind: Kind
    public var path = ""
    public var bundleID: String?
    public var isRunning = false
    /// Its place among the kept items.
    public var place: Int?

    public struct Program: Equatable, Sendable {
        public let bundleID: String?
        public let path: String
        public init(bundleID: String?, path: String) {
            self.bundleID = bundleID
            self.path = path
        }
    }

    public static let finder = "com.apple.finder"

    /// Finder, the kept apps, other running apps, folders, the Trash, then the widgets.
    public static func all(items: [DockItem], running: [Program], widgets: [DockWidget]) -> [DockTile] {
        func isRunning(_ item: DockItem) -> Bool {
            running.contains { DockItem(.app, path: $0.path, bundleID: $0.bundleID).isSame(as: item) }
        }
        var tiles = [
            DockTile(
                id: finder, kind: .app, path: "/System/Library/CoreServices/Finder.app", bundleID: finder,
                isRunning: true)
        ]
        var folders: [DockTile] = []
        for (place, item) in items.enumerated() where item.bundleID != finder {
            switch item.kind {
            case .app:
                tiles.append(
                    DockTile(
                        id: item.bundleID ?? item.path, kind: .app, path: item.path, bundleID: item.bundleID,
                        isRunning: isRunning(item), place: place))
            case .space: tiles.append(DockTile(id: "space \(place)", kind: .space, place: place))
            case .folder:
                folders.append(DockTile(id: item.path, kind: .folder, path: item.path, place: place))
            }
        }
        for program in running {
            let id = program.bundleID ?? program.path
            guard !tiles.contains(where: { $0.id == id }) else { continue }
            tiles.append(
                DockTile(
                    id: id, kind: .app, path: program.path, bundleID: program.bundleID, isRunning: true))
        }
        tiles.append(DockTile(id: "line", kind: .line))
        tiles += folders
        tiles.append(DockTile(id: "trash", kind: .trash))
        // A second entry with the same id would confuse everything that follows.
        var seen: Set<String> = []
        return (tiles + widgets.map { DockTile(id: "widget \($0.rawValue)", kind: .widget($0)) })
            .filter { seen.insert($0.id).inserted }
    }
}

/// Where everything in the Dock lies, seen from its middle. Pointer and pictures use the same numbers.
public struct DockLayout: Equatable, Sendable {
    public static let gap: CGFloat = 6
    /// Around the icons, inside of the glass.
    public static let padding: CGFloat = 8
    /// Between the two pieces of glass.
    public static let split: CGFloat = 10
    public static let line: CGFloat = 9
    public static let smallest: CGFloat = 20
    /// How much an icon under the pointer grows.
    public static let growth: CGFloat = 0.5

    public struct Slot: Equatable, Sendable {
        public var start: CGFloat
        public var width: CGFloat
        public var middle: CGFloat { start + width / 2 }
    }

    public let icon: CGFloat
    public private(set) var slots: [Slot] = []
    /// The two pieces of glass. The second is for the widgets.
    public private(set) var bars: [Slot] = []
    public var width: CGFloat { (bars.last.map { $0.start + $0.width } ?? 0) - (bars.first?.start ?? 0) }

    /// - Parameters:
    ///   - room: the width it must stay in, also with grown icons.
    ///   - pointer: from the middle of the Dock.
    public init(_ kinds: [DockTile.Kind], size: CGFloat, room: CGFloat, hover: DockHover, pointer: CGFloat?) {
        let units = kinds.reduce(CGFloat(0)) { $0 + Self.unit($1) }
        let grown = hover == .grow ? Self.growth * 2.6 : 0
        let fixed =
            CGFloat(kinds.count) * Self.gap + 4 * Self.padding + Self.split
            + CGFloat(kinds.count { $0 == .line }) * Self.line
        icon = max(min(size, ((room - fixed) / max(units + grown, 1)).rounded(.down)), Self.smallest)
        let rest = Self.place(kinds, icon, scale: { _ in 1 })
        guard hover == .grow, let pointer else {
            (slots, bars) = rest
            return
        }
        let reach = icon * 2.6
        (slots, bars) = Self.place(kinds, icon) { index in
            let distance = abs(rest.0[index].middle - pointer)
            guard distance < reach else { return 1 }
            return 1 + Self.growth * (cos(distance / reach * .pi) + 1) / 2
        }
    }

    private static func unit(_ kind: DockTile.Kind) -> CGFloat {
        switch kind {
        case .app, .folder, .trash: 1
        case .space: 0.5
        case .line: 0
        case .widget(let widget): widget.width
        }
    }

    private static func place(_ kinds: [DockTile.Kind], _ icon: CGFloat, scale: (Int) -> CGFloat)
        -> ([Slot], [Slot])
    {
        var slots: [Slot] = []
        var bars: [Slot] = []
        var x: CGFloat = 0
        var start: CGFloat = 0
        var isInWidgets = false
        for (index, kind) in kinds.enumerated() {
            var width = kind == .line ? line : unit(kind) * icon
            switch kind {
            case .widget:
                if !isInWidgets {
                    isInWidgets = true
                    if index > 0 {
                        bars.append(Slot(start: start, width: x - gap + padding - start))
                        x += padding - gap + split
                        start = x
                    }
                }
            case .app, .folder, .trash: width *= scale(index)
            case .space, .line: break
            }
            if x == start { x += padding }
            slots.append(Slot(start: x, width: width))
            x += width + gap
        }
        if !kinds.isEmpty { bars.append(Slot(start: start, width: x - gap + padding - start)) }
        let half = (bars.last.map { $0.start + $0.width } ?? 0) / 2
        return (
            slots.map { Slot(start: $0.start - half, width: $0.width) },
            bars.map { Slot(start: $0.start - half, width: $0.width) }
        )
    }

    /// The tile under the pointer. The gap between two belongs to the nearer one.
    public func index(at x: CGFloat) -> Int? {
        guard bars.contains(where: { x >= $0.start && x <= $0.start + $0.width }) else { return nil }
        return slots.indices.first {
            x >= slots[$0].start - Self.gap / 2 && x < slots[$0].start + slots[$0].width + Self.gap / 2
        }
    }
}

public enum DockOrder {
    /// Moves a kept item in front of or behind another one. Folders stay among folders, apps among apps.
    public static func move(_ items: [DockItem], from: Int, to: Int) -> [DockItem] {
        guard items.indices.contains(from), items.indices.contains(to), from != to,
            (items[from].kind == .folder) == (items[to].kind == .folder)
        else { return items }
        var items = items
        items.insert(items.remove(at: from), at: to)
        return items
    }
}

/// What Apple's Dock was set to before Snugbar hid it. Nil means the user never set it.
public struct AppleDockBefore: Codable, Equatable, Sendable {
    public var hides: Bool?
    public var delay: Double?
    public init(hides: Bool?, delay: Double?) {
        self.hides = hides
        self.delay = delay
    }
    /// So long that the pointer never brings it back.
    public static let hiddenDelay = 1000.0
    /// Our own values, left by an end without giving back. They must never be taken for the user's.
    public var isOurs: Bool { hides == true && (delay ?? 0) >= Self.hiddenDelay }
}
