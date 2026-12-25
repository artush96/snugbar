import Foundation
import Testing

@testable import SnugbarCore

struct DockRulesTests {
    private func app(_ id: String) -> DockItem {
        DockItem(.app, path: "/Applications/\(id).app", bundleID: id)
    }
    private func program(_ id: String) -> DockTile.Program {
        DockTile.Program(bundleID: id, path: "/Applications/\(id).app")
    }

    @Test func appleDockIsRead() {
        func tile(_ type: String, _ url: String, _ id: String? = nil) -> [String: Any] {
            var data: [String: Any] = ["file-data": ["_CFURLString": url, "_CFURLStringType": 15]]
            data["bundle-identifier"] = id
            return ["tile-type": type, "tile-data": data]
        }
        let apps: [[String: Any]] = [
            tile("file-tile", "file:///Applications/My%20App.app/", "my.app"), ["tile-type": "spacer-tile"],
            ["tile-type": "small-spacer-tile", "tile-data": [:]], tile("file-tile", "file:///a/letter.txt"),
            tile("file-tile", "https://example.com/x.app"), ["tile-type": "new-thing"], [:],
        ]
        let found = DockItem.imported(
            apps: apps, others: [tile("directory-tile", "file:///Users/me/Downloads/")])
        #expect(
            found == [
                DockItem(.app, path: "/Applications/My App.app", bundleID: "my.app"), DockItem(.space),
                DockItem(.space), DockItem(.folder, path: "/Users/me/Downloads", folder: DockFolder()),
            ])
    }

    @Test func folderChoicesAreReadFromApple() {
        let look = DockFolder(imported: ["arrangement": 5, "displayas": 0, "showas": 3])
        #expect(look == DockFolder(view: .list, order: .kind))
        #expect(DockFolder(imported: ["arrangement": 77]) == DockFolder())
        #expect(
            DockFolder.View.automatic.real(for: 9) == .fan && DockFolder.View.automatic.real(for: 10) == .grid
        )
        #expect(DockFolder.View.list.real(for: 1) == .list)
    }

    @Test func tilesInOrder() {
        var hidden = app("d")
        hidden.spot = .menuBar
        var both = DockItem(.widget, widget: .clock)
        both.spot = .both
        let items = [
            both, DockItem(.split), DockItem.finder, app("a"), DockItem(.space), app("b"), DockItem(.line),
            hidden,
            DockItem(.trash), DockItem(.widget, widget: .awake),
        ]
        let running = [program("b"), program("c"), program(DockTile.finder), program("c"), program("d")]
        let tiles = DockTile.all(items: items, running: running) { $0 != .awake }
        #expect(
            tiles.map(\.id) == [
                "widget clock", "split 1", DockTile.finder, "a", "space 4", "b", "c", "line 6", "trash",
            ])
        #expect(tiles.filter(\.isRunning).map(\.id) == [DockTile.finder, "b", "c"])
        #expect(tiles.map(\.place) == [0, 1, 2, 3, 4, 5, nil, 6, 8])
        #expect(
            DockTile.inMenuBar(items: items, running: running) { _ in true }.map(\.id) == [
                "widget clock", "d",
            ])
    }

    @Test func minimisedWindowsHaveTheirPlace() {
        func window(_ id: UInt32, _ isMinimized: Bool = true) -> AppWindow {
            AppWindow(
                id: id, process: 1, app: "/a", title: "T", size: CGSize(width: 800, height: 500),
                isMinimized: isMinimized)
        }
        func ids(_ items: [DockItem]) -> [String] {
            let tiles = DockTile.all(items: items, running: []) { _ in true }
            return DockTile.adding([window(1), window(2, false), window(3)], to: tiles).map(\.id)
        }
        let clock = DockItem(.widget, widget: .clock)
        let finder = DockTile.finder
        #expect(
            ids([.finder, DockItem(.trash), clock]) == [
                finder, "window 1", "window 3", "trash", "widget clock",
            ])
        #expect(
            ids([clock, DockItem(.split), .finder, DockItem(.split), clock])
                == ["widget clock", "split 1", finder, "window 1", "window 3", "split 3", "widget clock"])
        #expect(ids([]) == ["window 1", "window 3"])
        // Only the real size makes a good picture.
        #expect(window(1, false).isWhole(at: CGSize(width: 800, height: 501)))
        #expect(!window(1, false).isWhole(at: CGSize(width: 190, height: 212)))
        #expect(!window(1).isWhole(at: CGSize(width: 800, height: 500)))
        #expect(!window(1, false).isWhole(at: .zero))
    }

    @Test func everySideCountsFromItsEdge() {
        // A second screen, left of the first and lower.
        let screen = CGRect(x: -1000, y: -300, width: 1000, height: 800)
        let area = CGRect(x: -1000, y: -300, width: 1000, height: 760)
        let view = CGSize(width: 100, height: 400)
        for side in DockSide.allCases {
            let geometry = DockGeometry(side: side, screen: screen, area: area)
            for (along, away) in [(0, 0), (-120, 30), (250, 5)] as [(CGFloat, CGFloat)] {
                let place = geometry.rect(along: along, length: 0, away: away, depth: 0).origin
                #expect(
                    geometry.along(place) == along && geometry.away(place) == away && area.contains(place)
                        || side == .right && away == 0)
            }
            // Always inside, also beside the last icon.
            for middle in [-900, 0, 900] as [CGFloat] {
                let card = geometry.rect(of: CGSize(width: 300, height: 200), beside: middle, away: 70)
                #expect(area.contains(card) && card.size == CGSize(width: 300, height: 200))
            }
            #expect(
                geometry.size(along: 7, depth: 3)
                    == (side.isUpright ? CGSize(width: 3, height: 7) : CGSize(width: 7, height: 3)))
            // One step away from the edge is the same as one step inward.
            let near = geometry.point(along: 10, away: 20, in: view)
            let far = geometry.point(along: 10, away: 25, in: view)
            #expect(CGSize(width: far.x - near.x, height: far.y - near.y) == geometry.inward(5))
        }
        // The first icon is the upper one.
        let left = DockGeometry(side: .left, screen: screen, area: area)
        #expect(
            left.rect(along: -100, length: 10, depth: 5).minY
                > left.rect(along: 100, length: 10, depth: 5).minY)
        #expect(left.length == 760 && DockGeometry(side: .bottom, screen: screen, area: area).length == 1000)
        // What is too large shows its beginning.
        #expect(
            DockGeometry.keep(CGRect(x: 0, y: 0, width: 2000, height: 900), in: area).origin
                == CGPoint(x: -1000, y: -440))
    }

    @Test func uprightWidgetsAreAsLongAsAnIcon() {
        let kinds: [DockTile.Kind] = [.app, .widget(.clock), .line]
        let layout = DockLayout(kinds, size: 50, room: 2000, hover: .none, pointer: nil, isUpright: true)
        #expect(layout.slots.map(\.width) == [50, 50, DockLayout.line])
    }

    @Test func splitsMakeAnyNumberOfPieces() throws {
        for count in 0..<7 {
            let kinds = [.app] + Array(repeating: [DockTile.Kind.split, .app], count: count).flatMap(\.self)
            let layout = DockLayout(kinds, size: 50, room: 2000, hover: .none, pointer: nil)
            #expect(layout.bars.count == count + 1 && layout.slots.count == kinds.count)
        }
        // Two splits in a row and one at the end: empty pieces to put something on.
        let layout = DockLayout(
            [.app, .split, .split, .app, .split], size: 50, room: 2000, hover: .none, pointer: nil)
        #expect(layout.bars.map(\.tiles) == [0..<1, 2..<2, 3..<4, 5..<5])
        #expect(layout.bars.allSatisfy { $0.slot.width == 66 })
        #expect(layout.index(at: layout.bars[1].slot.middle) == nil)
        #expect(layout.bar(at: layout.bars[1].slot.middle)?.tiles == 2..<2)
        let landing = try #require(layout.landing(at: layout.bars[3].slot.middle + 500))
        #expect(landing.tile == 5 && landing.mark == layout.bars[3].slot.middle)
    }

    @Test func anythingLandsInAnyPiece() throws {
        let items = [
            DockItem.finder, app("a"), DockItem(.split), DockItem(.widget, widget: .clock), DockItem(.split),
            DockItem(.split), DockItem(.trash),
        ]
        let tiles = DockTile.all(items: items, running: [program("x")]) { _ in true }
        #expect(tiles[2].id == "x" && tiles[2].place == nil)
        let layout = DockLayout(tiles.map(\.kind), size: 50, room: 2000, hover: .none, pointer: nil)
        func drop(_ from: Int, at x: CGFloat) throws -> [String] {
            let landing = try #require(layout.landing(at: x))
            let to = DockOrder.place(
                in: landing.bar.tiles, before: landing.tile, tiles: tiles, count: items.count)
            return DockOrder.move(items, from: from, to: to).map {
                $0.bundleID ?? $0.widget?.rawValue ?? $0.kind.rawValue
            }
        }
        let finder = DockItem.finderID
        #expect(
            try drop(3, at: layout.slots[0].start - 5)
                == ["clock", finder, "a", "split", "split", "split", "trash"])
        #expect(
            try drop(3, at: layout.bars[2].slot.middle)
                == [finder, "a", "split", "split", "clock", "split", "trash"])
        #expect(
            try drop(1, at: layout.bars[3].slot.end)
                == [finder, "split", "clock", "split", "split", "trash", "a"])
        // Behind the running app, which has no place of its own.
        #expect(
            try drop(6, at: layout.slots[2].end)
                == [finder, "a", "trash", "split", "clock", "split", "split"])
        // Let go where it was.
        for place in items.indices where items[place].kind != .split {
            let tile = try #require(tiles.firstIndex { $0.place == place })
            let landing = try #require(layout.landing(at: layout.slots[tile].middle))
            let to = DockOrder.place(
                in: landing.bar.tiles, before: landing.tile, tiles: tiles, count: items.count)
            #expect(DockOrder.move(items, from: place, to: to) == items)
        }
        #expect(DockOrder.split(before: 3, in: items) == 2 && DockOrder.split(before: 1, in: items) == nil)
        #expect(DockOrder.split(before: 0, in: items) == nil)
    }

    @Test func everythingFitsOnTheScreen() throws {
        let kinds =
            Array(repeating: DockTile.Kind.app, count: 20) + [
                .line, .folder, .trash, .split, .widget(.clock), .widget(.awake),
            ]
        for hover in DockHover.allCases {
            for room in [900.0, 1400, 3000] {
                for pointer in [nil, 0, -300.0] as [CGFloat?] {
                    let layout = DockLayout(kinds, size: 88, room: room, hover: hover, pointer: pointer)
                    #expect(layout.width <= room, "\(hover) \(room) \(layout.width)")
                    #expect(layout.slots.count == kinds.count && layout.bars.count == 2)
                    for (one, next) in zip(layout.slots, layout.slots.dropFirst()) {
                        #expect(one.end <= next.start)
                    }
                    // Even on both sides, and nothing outside of the glass.
                    let (first, last) = try (
                        #require(layout.bars.first).slot, #require(layout.bars.last).slot
                    )
                    #expect(abs(first.start + last.start + last.width) < 0.01)
                    #expect(layout.slots[0].start == first.start + DockLayout.padding)
                    let end = layout.slots[kinds.count - 1]
                    #expect(abs(end.start + end.width + DockLayout.padding - last.start - last.width) < 0.01)
                }
            }
        }
        #expect(DockLayout(kinds, size: 50, room: 3000, hover: .rise, pointer: 0).icon == 50)
        let crowd = Array(repeating: DockTile.Kind.app, count: 300)
        #expect(
            DockLayout(crowd, size: 50, room: 900, hover: .rise, pointer: nil).icon == DockLayout.smallest)
        #expect(DockLayout([], size: 50, room: 900, hover: .grow, pointer: 0).bars.count == 1)
    }

    @Test func growingIsLargestUnderThePointer() {
        let kinds = Array(repeating: DockTile.Kind.app, count: 9)
        let rest = DockLayout(kinds, size: 50, room: 2000, hover: .grow, pointer: nil)
        let grown = DockLayout(kinds, size: 50, room: 2000, hover: .grow, pointer: rest.slots[4].middle)
        #expect(grown.slots[4].width == 75 && grown.slots[3].width < 75 && grown.slots[0].width == 50)
        #expect(grown.index(at: grown.slots[4].middle) == 4)
    }

    @Test func tileUnderThePointer() {
        let layout = DockLayout(
            [.app, .app, .split, .widget(.clock)], size: 50, room: 2000, hover: .none, pointer: nil)
        for index in [0, 1, 3] { #expect(layout.index(at: layout.slots[index].middle) == index) }
        #expect(layout.index(at: layout.slots[0].start + 52) == 0)
        #expect(layout.index(at: layout.slots[1].start - 2) == 1)
        #expect(layout.index(at: 5000) == nil)
        // Between the two pieces of glass there is nothing.
        #expect(layout.index(at: layout.bars[1].slot.start - 4) == nil)
    }

    @Test func hiding() {
        #expect(DockHiding.never.isShown(isCovered: true, isWanted: false))
        #expect(!DockHiding.smart.isShown(isCovered: true, isWanted: false))
        #expect(!DockHiding.fullScreen.isShown(isCovered: true, isWanted: false))
        #expect(DockHiding.fullScreen.isShown(isCovered: false, isWanted: false))
        #expect(DockHiding.smart.isShown(isCovered: false, isWanted: false))
        #expect(!DockHiding.always.isShown(isCovered: false, isWanted: false))
        for hiding in DockHiding.allCases { #expect(hiding.isShown(isCovered: true, isWanted: true)) }
    }

    @Test func moving() {
        let items = [app("a"), app("b"), app("c")]
        #expect(DockOrder.move(items, from: 0, to: 2) == [items[1], items[0], items[2]])
        #expect(DockOrder.move(items, from: 2, to: 0) == [items[2], items[0], items[1]])
        #expect(DockOrder.move(items, from: 0, to: 3) == [items[1], items[2], items[0]])
        for (from, to) in [(7, 0), (0, 4), (0, -1), (1, 1), (1, 2)] {
            #expect(DockOrder.move(items, from: from, to: to) == items)
        }
    }

    @Test func theFirstVersionIsTakenOver() throws {
        let old =
            #"{"dock":{"items":[{"kind":"app","path":"/a"},{"kind":"space","path":""},{"kind":"folder","path":"/f"}],"widgets":["clock","moon","timer"]}}"#
        let read = try JSONDecoder().decode(AppSettings.self, from: Data(old.utf8))
        #expect(
            read.dock.items == [
                .finder, DockItem(.app, path: "/a"), DockItem(.space), DockItem(.line),
                DockItem(.folder, path: "/f"),
                DockItem(.trash), DockItem(.split), DockItem(.widget, widget: .clock),
                DockItem(.widget, widget: .timer),
            ])
        // Saved again it is not taken over twice.
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(read)) == read)
    }

    @Test func finderAndTrashAreAlwaysThere() {
        let items = DockItem.completed([app("a"), app("a"), DockItem(.split), DockItem(.split)])
        #expect(items == [.finder, app("a"), DockItem(.trash), DockItem(.split), DockItem(.split)])
        #expect(items.map(\.canGo) == [false, true, false, true, true])
    }

    @Test func settingsStayReadable() throws {
        var settings = AppSettings()
        settings.dock.items = [
            .finder, app("a"), DockItem(.space), DockItem(.split),
            DockItem(.widget, widget: .timer, spot: .both),
            DockItem(.folder, path: "/f", folder: DockFolder(view: .fan, isStack: true, order: .kind)),
            DockItem(.trash, spot: .menuBar),
        ]
        settings.dock.hiding = .always
        settings.dock.side = .right
        settings.dock.screens = .all
        settings.dock.showsPreviews = false
        settings.dock.showsMinimized = false
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)) == settings)
        let odd =
            #"{"dock":{"isOn":true,"size":900,"hover":"spin","side":"top","screens":7,"items":[{"kind":"app","path":"/a","spot":"moon"},{"kind":"star"},{"kind":"widget","widget":"moon"}]}}"#
        let read = try JSONDecoder().decode(AppSettings.self, from: Data(odd.utf8)).dock
        #expect(read.isOn && read.size == 88 && read.hover == .rise)
        #expect(read.items == [.finder, DockItem(.app, path: "/a"), DockItem(.trash)])
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).dock
        #expect(!old.isOn && !old.hidesAppleDock && old.items == nil)
    }
}
