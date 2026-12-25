import CoreGraphics
import Foundation

/// Where an icon is shown.
public enum DockSpot: String, Codable, CaseIterable, Sendable {
    case dock, menuBar, both
    public var isInDock: Bool { self != .menuBar }
    public var isInMenuBar: Bool { self != .dock }
}

/// How a folder looks and opens. The same choices as in the Dock of the Mac.
public struct DockFolder: Codable, Equatable, Sendable {
    public enum View: String, Codable, CaseIterable, Sendable {
        case automatic, fan, grid, list
        /// Few files as a fan, more as a grid.
        public func real(for count: Int) -> View {
            self == .automatic ? (count <= DockFolder.mostInFan ? .fan : .grid) : self
        }
    }
    public enum Order: String, Codable, CaseIterable, Sendable { case name, added, changed, made, kind }

    public static let mostInFan = 9

    public var view = View.automatic
    /// Its newest files on top of each other, instead of the folder.
    public var isStack = false
    public var order = Order.added

    public init(view: View = .automatic, isStack: Bool = false, order: Order = .added) {
        self.view = view
        self.isStack = isStack
        self.order = order
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        view = (try? values.decode(View.self, forKey: .view)) ?? view
        isStack = (try? values.decode(Bool.self, forKey: .isStack)) ?? isStack
        order = (try? values.decode(Order.self, forKey: .order)) ?? order
    }

    init(imported data: [String: Any]) {
        view =
            switch data["showas"] as? Int {
            case 1: .fan
            case 2: .grid
            case 3: .list
            default: .automatic
            }
        // Not as a stack: its pictures would make macOS ask for the folder before the user clicked anything.
        order =
            switch data["arrangement"] as? Int {
            case 1: .name
            case 3: .changed
            case 4: .made
            case 5: .kind
            default: .added
            }
    }
}

/// Something the user keeps in the Dock, in one list from left to right.
public struct DockItem: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case app, folder, trash, widget, space, line
        /// A new piece of glass begins behind it.
        case split
        /// There can be many, and one is like the other.
        public var isGap: Bool { self == .space || self == .line || self == .split }
    }

    public var kind: Kind
    public var path: String
    public var bundleID: String?
    public var widget: DockWidget?
    public var spot: DockSpot
    /// Nil until it was asked from the Dock of the Mac or chosen here.
    public var folder: DockFolder?

    public init(
        _ kind: Kind, path: String = "", bundleID: String? = nil, widget: DockWidget? = nil,
        spot: DockSpot = .dock, folder: DockFolder? = nil
    ) {
        self.kind = kind
        self.path = path
        self.bundleID = bundleID
        self.widget = widget
        self.spot = spot
        self.folder = folder
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        kind = try values.decode(Kind.self, forKey: .kind)
        path = (try? values.decode(String.self, forKey: .path)) ?? ""
        bundleID = try? values.decode(String.self, forKey: .bundleID)
        widget = try? values.decode(DockWidget.self, forKey: .widget)
        spot = (try? values.decode(DockSpot.self, forKey: .spot)) ?? .dock
        folder = try? values.decode(DockFolder.self, forKey: .folder)
        // A widget of a newer version.
        if kind == .widget, widget == nil { throw CocoaError(.coderReadCorrupt) }
    }

    public static let finderID = "com.apple.finder"
    public static let finder = DockItem(
        .app, path: "/System/Library/CoreServices/Finder.app", bundleID: finderID)
    public static let startWidgets: [DockWidget] = [.clock, .battery, .activity, .awake, .microphone]

    /// These are always there: without them the user would miss a part of the Mac.
    public var canGo: Bool { kind != .trash && bundleID != Self.finderID }

    public func isSame(as other: DockItem) -> Bool {
        guard kind == other.kind, !kind.isGap else { return false }
        if kind == .widget { return widget == other.widget }
        if let bundleID, let otherID = other.bundleID { return bundleID == otherID }
        return path == other.path
    }

    /// The usual order: Finder and apps, a line, folders and the Trash, and the widgets on a glass of their own.
    public static func arranged(_ kept: [DockItem], widgets: [DockItem]) -> [DockItem] {
        let kept = kept.filter { $0.bundleID != finderID && $0.kind != .trash }
        return [finder] + kept.filter { $0.kind != .folder } + [DockItem(.line)]
            + kept.filter { $0.kind == .folder } + [DockItem(.trash)]
            + (widgets.isEmpty ? [] : [DockItem(.split)] + widgets)
    }

    /// Without doubles, and with Finder and the Trash.
    public static func completed(_ items: [DockItem]) -> [DockItem] {
        var found: [DockItem] = []
        for item in items where !found.contains(where: { $0.isSame(as: item) }) { found.append(item) }
        if !found.contains(where: { $0.bundleID == finderID }) { found.insert(finder, at: 0) }
        if !found.contains(where: { $0.kind == .trash }) {
            found.insert(DockItem(.trash), at: found.firstIndex { $0.kind == .split } ?? found.count)
        }
        return found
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
            case "directory-tile": return DockItem(.folder, path: path, folder: DockFolder(imported: data))
            default: return nil
            }
        }
    }
}

public enum DockWidget: String, Codable, CaseIterable, Sendable {
    case clock, battery, activity, timer, awake, microphone, mirror, meeting, notes, copies, network, storage

    /// The tool that does the work. Without it the widget isn't shown.
    public var tool: ToolID? {
        switch self {
        case .clock, .battery, .timer, .meeting, .notes, .copies: nil
        case .activity, .network, .storage: .stats
        case .awake: .keepAwake
        case .microphone: .micMute
        case .mirror: .mirror
        }
    }
    /// As wide as so many icons.
    public var width: CGFloat {
        switch self {
        case .meeting: 2.6
        case .clock, .activity, .notes: 1.9
        case .network: 1.6
        case .battery, .timer, .storage: 1.4
        case .awake, .microphone, .mirror, .copies: 1
        }
    }
}

public enum DockHiding: String, Codable, CaseIterable, Sendable {
    /// Goes away while a window needs its place.
    case smart
    /// Goes away only while an app fills the whole screen.
    case fullScreen
    case never
    /// Only while the pointer is at the edge.
    case always

    /// - Parameter isCovered: by a window, or for `fullScreen` by an app that fills the screen.
    public func isShown(isCovered: Bool, isWanted: Bool) -> Bool {
        isWanted || self == .never || (self != .always && !isCovered)
    }
}

public enum DockHover: String, Codable, CaseIterable, Sendable { case rise, grow, none }

public struct DockSettings: Codable, Equatable, Sendable {
    public static let sizes: ClosedRange<Double> = 32...88

    public var isOn = false
    public var hidesAppleDock = false
    /// Nil until the Dock of the Mac was read for the first time.
    public var items: [DockItem]?
    public var side = DockSide.bottom
    public var screens = DockScreens.main
    public var size = 54.0
    public var hover = DockHover.rise
    public var hiding = DockHiding.smart
    public var showsBadges = true
    /// The windows of an app above its icon.
    public var showsPreviews = true
    public var showsMinimized = true

    public init() {}

    private enum OldKeys: CodingKey { case widgets }
    private struct Lenient: Decodable {
        let item: DockItem?
        init(from decoder: any Decoder) throws { item = try? DockItem(from: decoder) }
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? isOn
        hidesAppleDock = (try? values.decode(Bool.self, forKey: .hidesAppleDock)) ?? hidesAppleDock
        items = (try? values.decode([Lenient].self, forKey: .items))?.compactMap(\.item)
        // The first version kept the widgets apart from the rest.
        if let kept = items,
            let names = try? decoder.container(keyedBy: OldKeys.self).decode([String].self, forKey: .widgets)
        {
            items = DockItem.arranged(
                kept, widgets: names.compactMap(DockWidget.init).map { DockItem(.widget, widget: $0) })
        }
        items = items.map(DockItem.completed)
        if let size = try? values.decode(Double.self, forKey: .size), size.isFinite {
            self.size = min(max(size, Self.sizes.lowerBound), Self.sizes.upperBound)
        }
        side = (try? values.decode(DockSide.self, forKey: .side)) ?? side
        screens = (try? values.decode(DockScreens.self, forKey: .screens)) ?? screens
        hover = (try? values.decode(DockHover.self, forKey: .hover)) ?? hover
        hiding = (try? values.decode(DockHiding.self, forKey: .hiding)) ?? hiding
        showsBadges = (try? values.decode(Bool.self, forKey: .showsBadges)) ?? showsBadges
        showsPreviews = (try? values.decode(Bool.self, forKey: .showsPreviews)) ?? showsPreviews
        showsMinimized = (try? values.decode(Bool.self, forKey: .showsMinimized)) ?? showsMinimized
    }
}

/// A window of another app.
public struct AppWindow: Identifiable, Equatable, Sendable {
    public let id: UInt32
    public let process: Int32
    /// The path of its app.
    public let app: String
    public let title: String
    public let size: CGSize
    public var isMinimized: Bool

    public init(id: UInt32, process: Int32, app: String, title: String, size: CGSize, isMinimized: Bool) {
        self.id = id
        self.process = process
        self.app = app
        self.title = title
        self.size = size
        self.isMinimized = isMinimized
    }

    /// Windows that Stage Manager put aside are drawn small and tilted. A picture of that is no use.
    public func isWhole(at drawn: CGSize) -> Bool {
        !isMinimized && drawn.width > 1 && drawn.height > 1 && abs(drawn.width - size.width) < 3
            && abs(drawn.height - size.height) < 3
    }
}

/// One thing drawn in the Dock.
public struct DockTile: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case app, folder, trash, space, line, split
        case widget(DockWidget)
        /// A minimised window.
        case window(UInt32)
    }

    public let id: String
    public let kind: Kind
    public var path = ""
    public var bundleID: String?
    public var isRunning = false
    /// Its place among the kept items.
    public var place: Int?
    /// Of a window.
    public var title = ""

    public struct Program: Equatable, Sendable {
        public let bundleID: String?
        public let path: String
        public init(bundleID: String?, path: String) {
            self.bundleID = bundleID
            self.path = path
        }
    }

    public static let finder = DockItem.finderID

    init(
        id: String, kind: Kind, path: String = "", bundleID: String? = nil, isRunning: Bool = false,
        place: Int? = nil
    ) {
        self.id = id
        self.kind = kind
        self.path = path
        self.bundleID = bundleID
        self.isRunning = isRunning
        self.place = place
    }

    init(_ item: DockItem, place: Int, running: [Program]) {
        self.place = place
        path = item.path
        bundleID = item.bundleID
        switch item.kind {
        case .app:
            id = item.bundleID ?? item.path
            kind = .app
            isRunning =
                item.bundleID == Self.finder
                || running.contains {
                    DockItem(.app, path: $0.path, bundleID: $0.bundleID).isSame(as: item)
                }
        case .folder: (id, kind) = (item.path, .folder)
        case .trash: (id, kind) = ("trash", .trash)
        case .widget:
            let widget = item.widget ?? .clock
            (id, kind) = ("widget \(widget.rawValue)", .widget(widget))
        case .space: (id, kind) = ("space \(place)", .space)
        case .line: (id, kind) = ("line \(place)", .line)
        case .split: (id, kind) = ("split \(place)", .split)
        }
    }

    public var isWidget: Bool { if case .widget = kind { true } else { false } }

    /// What is in the Dock from left to right. Running apps that aren't kept come behind the last app beside Finder.
    /// - Parameter isReady: whether the tool behind a widget is on.
    public static func all(items: [DockItem], running: [Program], isReady: (DockWidget) -> Bool) -> [DockTile]
    {
        var tiles = items.enumerated()
            .filter { $0.element.spot.isInDock && ($0.element.widget.map(isReady) ?? true) }
            .map { DockTile($0.element, place: $0.offset, running: running) }
        var others: [DockTile] = []
        for program in running {
            let item = DockItem(.app, path: program.path, bundleID: program.bundleID)
            let id = program.bundleID ?? program.path
            guard !items.contains(where: { $0.isSame(as: item) }), !others.contains(where: { $0.id == id })
            else { continue }
            others.append(
                DockTile(id: id, kind: .app, path: program.path, bundleID: program.bundleID, isRunning: true))
        }
        // An app that was moved to another piece must not take them along.
        let home = tiles.firstIndex { $0.bundleID == finder } ?? 0
        let end = tiles[home...].firstIndex { $0.kind == .split } ?? tiles.count
        let start = tiles[..<home].lastIndex { $0.kind == .split } ?? 0
        let last =
            tiles[start..<end].lastIndex { $0.kind == .app } ?? tiles.lastIndex { $0.kind == .app } ?? -1
        tiles.insert(contentsOf: others, at: last + 1)
        return tiles
    }

    /// Minimised windows lie in front of the Trash. Without a Trash they come behind everything beside Finder.
    public static func adding(_ windows: [AppWindow], to tiles: [DockTile]) -> [DockTile] {
        let home = tiles.firstIndex { $0.bundleID == finder } ?? 0
        let place =
            tiles.firstIndex { $0.kind == .trash } ?? tiles[home...].firstIndex { $0.kind == .split }
            ?? tiles.count
        var tiles = tiles
        tiles.insert(
            contentsOf: windows.filter(\.isMinimized).map {
                var tile = DockTile(id: "window \($0.id)", kind: .window($0.id), path: $0.app)
                tile.title = $0.title
                return tile
            }, at: place)
        return tiles
    }

    /// What has an icon in the menu bar.
    public static func inMenuBar(items: [DockItem], running: [Program], isReady: (DockWidget) -> Bool)
        -> [DockTile]
    {
        items.enumerated()
            .filter {
                $0.element.spot.isInMenuBar && !$0.element.kind.isGap
                    && ($0.element.widget.map(isReady) ?? true)
            }
            .map { DockTile($0.element, place: $0.offset, running: running) }
    }
}

/// Where everything in the Dock lies, seen from its middle. Pointer and pictures use the same numbers.
public struct DockLayout: Equatable, Sendable {
    public static let gap: CGFloat = 6
    /// Around the icons, inside of the glass.
    public static let padding: CGFloat = 8
    /// Between two pieces of glass.
    public static let split: CGFloat = 10
    public static let line: CGFloat = 9
    public static let smallest: CGFloat = 20
    /// How much an icon under the pointer grows.
    public static let growth: CGFloat = 0.5

    public struct Slot: Equatable, Sendable {
        public var start: CGFloat
        public var width: CGFloat
        public var middle: CGFloat { start + width / 2 }
        public var end: CGFloat { start + width }
    }
    /// One piece of glass and what lies on it. An empty one is as wide as an icon, so something can be put there.
    public struct Bar: Equatable, Sendable {
        public var slot: Slot
        public var tiles: Range<Int>
    }

    public let icon: CGFloat
    public private(set) var slots: [Slot] = []
    public private(set) var bars: [Bar] = []
    public var width: CGFloat { (bars.last?.slot.end ?? 0) - (bars.first?.slot.start ?? 0) }

    /// - Parameters:
    ///   - room: the width it must stay in, also with grown icons.
    ///   - pointer: from the middle of the Dock.
    ///   - isUpright: below each other. Widgets are only as long as an icon then.
    public init(
        _ kinds: [DockTile.Kind], size: CGFloat, room: CGFloat, hover: DockHover, pointer: CGFloat?,
        isUpright: Bool = false
    ) {
        let pieces = Self.pieces(kinds)
        let units =
            kinds.reduce(CGFloat(0)) { $0 + Self.unit($1, isUpright) } + CGFloat(pieces.count { $0.isEmpty })
        let grown = hover == .grow ? Self.growth * 2.6 : 0
        let fixed =
            CGFloat(kinds.count) * Self.gap + CGFloat(pieces.count) * (2 * Self.padding + Self.split)
            + CGFloat(kinds.count { $0 == .line }) * Self.line
        icon = max(min(size, ((room - fixed) / max(units + grown, 1)).rounded(.down)), Self.smallest)
        let rest = Self.place(kinds, pieces, icon, isUpright, scale: { _ in 1 })
        guard hover == .grow, let pointer else {
            (slots, bars) = rest
            return
        }
        let reach = icon * 2.6
        (slots, bars) = Self.place(kinds, pieces, icon, isUpright) { index in
            let distance = abs(rest.0[index].middle - pointer)
            guard distance < reach else { return 1 }
            return 1 + Self.growth * (cos(distance / reach * .pi) + 1) / 2
        }
    }

    private static func pieces(_ kinds: [DockTile.Kind]) -> [Range<Int>] {
        var pieces: [Range<Int>] = []
        var start = 0
        for index in kinds.indices where kinds[index] == .split {
            pieces.append(start..<index)
            start = index + 1
        }
        return pieces + [start..<kinds.count]
    }

    private static func unit(_ kind: DockTile.Kind, _ isUpright: Bool) -> CGFloat {
        switch kind {
        case .app, .folder, .trash, .window: 1
        case .space: 0.5
        case .line, .split: 0
        case .widget(let widget): isUpright ? 1 : widget.width
        }
    }

    private static func place(
        _ kinds: [DockTile.Kind], _ pieces: [Range<Int>], _ icon: CGFloat, _ isUpright: Bool,
        scale: (Int) -> CGFloat
    ) -> ([Slot], [Bar]) {
        var slots: [Slot] = []
        var bars: [Bar] = []
        var x: CGFloat = 0
        for piece in pieces {
            if !bars.isEmpty {
                slots.append(Slot(start: x, width: split))
                x += split
            }
            let start = x
            x += padding
            for index in piece {
                var width = kinds[index] == .line ? line : unit(kinds[index], isUpright) * icon
                switch kinds[index] {
                case .app, .folder, .trash, .window: width *= scale(index)
                case .space, .line, .split, .widget: break
                }
                slots.append(Slot(start: x, width: width))
                x += width + gap
            }
            x += (piece.isEmpty ? icon : -gap) + padding
            bars.append(Bar(slot: Slot(start: start, width: x - start), tiles: piece))
        }
        let half = x / 2
        func centred(_ slot: Slot) -> Slot { Slot(start: slot.start - half, width: slot.width) }
        return (slots.map(centred), bars.map { Bar(slot: centred($0.slot), tiles: $0.tiles) })
    }

    public func bar(at x: CGFloat) -> Bar? { bars.first { x >= $0.slot.start && x <= $0.slot.end } }

    /// The tile under the pointer. The gap between two belongs to the nearer one.
    public func index(at x: CGFloat) -> Int? {
        bar(at: x)?.tiles.first { x >= slots[$0].start - Self.gap / 2 && x < slots[$0].end + Self.gap / 2 }
    }

    /// Where something let go here would land: in front of which tile, and where to draw the mark.
    public func landing(at x: CGFloat) -> (bar: Bar, tile: Int, mark: CGFloat)? {
        func distance(_ slot: Slot) -> CGFloat { max(slot.start - x, x - slot.end, 0) }
        guard let bar = bars.min(by: { distance($0.slot) < distance($1.slot) }) else { return nil }
        let tile = bar.tiles.first { x < slots[$0].middle } ?? bar.tiles.upperBound
        let mark =
            bar.tiles.isEmpty
            ? bar.slot.middle
            : tile < bar.tiles.upperBound
                ? slots[tile].start - Self.gap / 2 : slots[tile - 1].end + Self.gap / 2
        return (bar, tile, mark)
    }
}

public enum DockOrder {
    /// The place among the kept items for something that lands in front of a tile.
    public static func place(in bar: Range<Int>, before tile: Int, tiles: [DockTile], count: Int) -> Int {
        // Running apps that aren't kept have no place of their own.
        if let next = tiles[tile..<max(bar.upperBound, tile)].lazy.compactMap(\.place).first { return next }
        if let last = tiles[bar.lowerBound..<tile].lazy.reversed().compactMap(\.place).first {
            return last + 1
        }
        if bar.lowerBound > 0, let split = tiles[bar.lowerBound - 1].place { return split + 1 }
        return tiles.indices.contains(bar.upperBound) ? tiles[bar.upperBound].place ?? count : count
    }

    /// - Parameter to: in front of which item, counted before the move.
    public static func move(_ items: [DockItem], from: Int, to: Int) -> [DockItem] {
        guard items.indices.contains(from), (0...items.count).contains(to) else { return items }
        var items = items
        let item = items.remove(at: from)
        items.insert(item, at: to > from ? to - 1 : to)
        return items
    }

    /// The split in front of the piece that begins with this item. Nil when it doesn't begin one.
    public static func split(before place: Int, in items: [DockItem]) -> Int? {
        guard items.indices.contains(place),
            let before = items[..<place].lastIndex(where: { $0.spot.isInDock }), items[before].kind == .split
        else { return nil }
        return before
    }
}

/// What Apple's Dock was set to before Snugbar hid it. Nil means the user never set it.
public struct AppleDockBefore: Codable, Equatable, Sendable {
    public var hides: Bool?
    public var delay: Double?
    /// Where it was. Nil is the edge that macOS chooses, the bottom.
    public var side: String?
    /// Whether we moved it. Files of older versions don't have this.
    public var isMoved: Bool?
    public init(hides: Bool?, delay: Double?, side: String? = nil, isMoved: Bool? = nil) {
        self.hides = hides
        self.delay = delay
        self.side = side
        self.isMoved = isMoved
    }

    /// In full screen macOS opens its Dock at the edge even with a long delay. So it waits at another edge than ours.
    /// - Returns: the place of before when it is free, otherwise one that is.
    public static func side(before: String?, ours: DockSide) -> String {
        let before = before ?? DockSide.bottom.rawValue
        guard before == ours.rawValue else { return before }
        // Never the left: there macOS has the windows of Stage Manager and would move them to the right.
        return (ours == .right ? DockSide.bottom : .right).rawValue
    }
    /// So long that the pointer never brings it back.
    public static let hiddenDelay = 1000.0
    /// Our own values, left by an end without giving back. They must never be taken for the user's.
    public var isOurs: Bool { hides == true && (delay ?? 0) >= Self.hiddenDelay }
}
