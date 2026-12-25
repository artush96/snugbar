import AppKit
import Observation
import SnugbarCore

/// A screen, as the Dock needs it. Tests make up their own.
struct DockScreen: Equatable {
    let id: CGDirectDisplayID
    let frame: CGRect
    /// Without the menu bar and the Dock of the Mac.
    let free: CGRect

    /// The room of the Mac's Dock belongs to us while it is hidden. macOS still counts it for a while, and may not tell
    /// when it stops. The menu bar stays free.
    var withoutMacDock: DockScreen {
        DockScreen(
            id: id, frame: frame,
            free: CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: free.maxY - frame.minY))
    }

    /// The one with the menu bar comes first.
    @MainActor static var all: [DockScreen] {
        NSScreen.screens.map { screen in
            let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            return DockScreen(id: id ?? 0, frame: screen.frame, free: screen.visibleFrame)
        }
    }
}

/// What letting go of dragged files here would do.
struct DockDrop {
    enum Target: Equatable {
        /// The tile takes them.
        case tile(String)
        /// They get a place of their own in the Dock.
        case gap
    }

    let target: Target
    let operation: NSDragOperation
    let title: String
    /// Shown instead of the picture of the tile.
    var symbol: String?
    let act: () -> Void
}

/// The Dock on one screen: where the pointer is, what is dragged, and whether it is hidden. What lies in it is the same everywhere.
@MainActor
@Observable
final class DockPlace {
    private(set) var screen: DockScreen
    private(set) var geometry: DockGeometry
    /// Along the edge, from the middle of the Dock.
    private(set) var pointer: CGFloat?
    /// The tile that follows the pointer.
    private(set) var dragged: (id: String, by: CGFloat)?
    /// Files over the Dock, and where they would go.
    private(set) var landing: (target: DockDrop.Target, title: String, symbol: String?, at: CGFloat)?
    /// The tile that is held down.
    private(set) var pressed: String?
    private(set) var isCovered = false
    private(set) var isWanted = false

    // The Dock owns its places and closes their windows before it goes.
    @ObservationIgnored unowned let dock: Dock
    @ObservationIgnored private(set) var window: DockWindow?
    /// A card over the Dock keeps it there.
    @ObservationIgnored var isHeld = false

    init(dock: Dock, screen: DockScreen) {
        self.dock = dock
        self.screen = screen
        geometry = DockGeometry(side: dock.options.side, screen: screen.frame, area: screen.free)
    }

    func open() { if window == nil { window = DockWindow(dock: dock, place: self) } }

    func close() {
        window?.close()
        window = nil
    }

    func update(_ screen: DockScreen) {
        if self.screen != screen { self.screen = screen }
        let new = DockGeometry(side: dock.options.side, screen: screen.frame, area: screen.free)
        if geometry != new {
            geometry = new
            window?.closeCard()
        }
        window?.update()
    }

    func setCovered(_ isCovered: Bool) {
        if self.isCovered != isCovered { self.isCovered = isCovered }
        window?.update()
    }

    func layout(pointer: CGFloat?) -> DockLayout {
        DockLayout(
            dock.tiles.map(\.kind), size: dock.options.size, room: geometry.length - 2 * Theme.Space.large,
            hover: dock.options.hover, pointer: pointer, isUpright: geometry.side.isUpright)
    }
    var layout: DockLayout { layout(pointer: dragged == nil ? pointer : nil) }
    var isShown: Bool { dock.options.hiding.isShown(isCovered: isCovered, isWanted: isWanted) }

    /// The tile under the pointer.
    var hovered: Int? { dragged == nil ? pointer.flatMap { layout.index(at: $0) } : nil }
    var hoveredTile: DockTile? {
        hovered.flatMap { dock.tiles.indices.contains($0) ? dock.tiles[$0] : nil }
    }

    // MARK: Pointer

    /// - Parameter x: along the edge from the middle, nil when the pointer left.
    func point(at x: CGFloat?) {
        // The menu of a tile belongs to the Dock.
        if x == nil, dock.hasOpenMenu || isHeld || dragged != nil { return }
        if pointer != x { pointer = x }
        let wants = x != nil
        if isWanted != wants { isWanted = wants }
        window?.update()
    }

    func press(_ id: String?) { if pressed != id { pressed = id } }
    func drag(_ id: String, by distance: CGFloat) { dragged = (id, distance) }

    /// - Parameter isFar: let go far away from the edge, which takes it out.
    func drop(isFar: Bool) {
        guard let dragged else { return }
        self.dragged = nil
        guard let index = dock.tiles.firstIndex(where: { $0.id == dragged.id }) else { return }
        let tile = dock.tiles[index]
        let x = layout.slots[index].middle + dragged.by
        guard let from = tile.place, dock.items.indices.contains(from) else {
            // A running app that wasn't kept until now.
            guard !isFar, tile.kind == .app else { return }
            return dock.keep(
                DockItem(.app, path: tile.path, bundleID: tile.bundleID), before: landingPlace(at: x))
        }
        if isFar { return dock.takeOut(at: from) }
        guard let to = landingPlace(at: x) else { return }
        dock.move(from: from, to: to)
    }

    /// The place among the kept items for something let go here.
    func landingPlace(at x: CGFloat) -> Int? {
        layout.landing(at: x).map {
            DockOrder.place(in: $0.bar.tiles, before: $0.tile, tiles: dock.tiles, count: dock.items.count)
        }
    }

    /// Where the dragged icon would land.
    var mark: CGFloat? {
        if let landing, landing.target == .gap { return layout.landing(at: landing.at)?.mark }
        guard let dragged, let index = dock.tiles.firstIndex(where: { $0.id == dragged.id }) else {
            return nil
        }
        let layout = layout
        return layout.landing(at: layout.slots[index].middle + dragged.by)?.mark
    }

    /// - Parameter drop: nil when the files left, or can't go here.
    func show(_ drop: DockDrop?, at x: CGFloat) {
        landing = drop.map { ($0.target, $0.title, $0.symbol, x) }
    }

    /// What dropping these files here would do. Nil when nothing.
    /// - Parameters:
    ///   - tile: nil on the glass between the icons, or on an empty piece.
    ///   - offers: what the app they come from allows.
    func takes(
        _ files: [URL], on tile: DockTile?, at x: CGFloat, offers: NSDragOperation = [.move, .copy, .generic]
    ) -> DockDrop? {
        guard !files.isEmpty else { return nil }
        let dock = dock
        func first(_ wanted: [NSDragOperation]) -> NSDragOperation? { wanted.first(where: offers.contains) }
        if let tile, tile.kind == .trash {
            if files.allSatisfy(dock.isDisk) {
                return first([.generic, .move, .copy, .link]).map {
                    DockDrop(
                        target: .tile(tile.id), operation: $0, title: Strings.dockEject, symbol: "eject.fill"
                    ) { Task { await dock.eject(files) } }
                }
            }
            return first([.generic, .move]).map {
                DockDrop(target: .tile(tile.id), operation: $0, title: Strings.dockDropTrash) {
                    Task { await dock.trash(files) }
                }
            }
        }
        let anything = first([.generic, .link, .copy, .move])
        let kept = files.compactMap { url -> DockItem? in
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else {
                return nil
            }
            let path = Files.plain(url)
            return url.pathExtension == "app"
                ? DockItem(.app, path: path, bundleID: Bundle(url: url)?.bundleIdentifier)
                : DockItem(.folder, path: path)
        }
        // Apps, and folders that aren't let go on an app, are to be kept. The rest is opened with the app below it.
        let isForDock =
            kept.count == files.count && (kept.allSatisfy { $0.kind == .app } || tile?.kind != .app)
        // Folders and apps can go into a folder or beside it: its middle takes them. An installed app stays where it is.
        let isInstalled = kept.contains {
            $0.kind == .app && ["/Applications/", "/System/"].contains(where: $0.path.hasPrefix)
        }
        if let tile, tile.kind == .folder, !isForDock || (!isInstalled && isMiddle(x, of: tile)),
            let drop = DroppedFiles(files, to: tile.path, offers: offers, paths: dock.paths)
        {
            return DockDrop(
                target: .tile(tile.id),
                operation: drop.verb == .move ? first([.move, .generic]) ?? .move : .copy,
                title: Strings.dockDrop(drop.verb, DockPictures.name(of: tile))
            ) { Task { await dock.place(drop, in: tile) } }
        }
        guard let anything else { return nil }
        if isForDock {
            return DockDrop(target: .gap, operation: anything, title: Strings.dockKeep) {
                for item in kept { dock.keep(item, before: self.landingPlace(at: x)) }
            }
        }
        if let tile, tile.kind == .app, tile.id != DockTile.finder {
            let title = Strings.dockDropOpen(DockPictures.name(of: tile))
            return DockDrop(target: .tile(tile.id), operation: anything, title: title) {
                dock.open(files, with: tile)
            }
        }
        return nil
    }

    private func isMiddle(_ x: CGFloat, of tile: DockTile) -> Bool {
        guard let index = dock.tiles.firstIndex(where: { $0.id == tile.id }) else { return false }
        let slot = layout.slots[index]
        return abs(x - slot.middle) < slot.width * 0.32
    }
}
