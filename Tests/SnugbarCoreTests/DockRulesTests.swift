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
                DockItem(.space), DockItem(.folder, path: "/Users/me/Downloads"),
            ])
    }

    @Test func tilesInOrder() {
        let tiles = DockTile.all(
            items: [
                DockItem(.folder, path: "/f"), app("a"), DockItem(.space), app("b"), app("a"),
                app(DockTile.finder),
            ],
            running: [program("b"), program("c"), program(DockTile.finder), program("c")], widgets: [.clock])
        #expect(
            tiles.map(\.id) == [
                DockTile.finder, "a", "space 2", "b", "c", "line", "/f", "trash", "widget clock",
            ])
        #expect(tiles.filter(\.isRunning).map(\.id) == [DockTile.finder, "b", "c"])
        #expect(tiles.map(\.place) == [nil, 1, 2, 3, nil, nil, 0, nil, nil])
    }

    @Test func everythingFitsOnTheScreen() throws {
        let kinds =
            Array(repeating: DockTile.Kind.app, count: 20) + [
                .line, .folder, .trash, .widget(.clock), .widget(.awake),
            ]
        for hover in DockHover.allCases {
            for room in [900.0, 1400, 3000] {
                for pointer in [nil, 0, -300.0] as [CGFloat?] {
                    let layout = DockLayout(kinds, size: 88, room: room, hover: hover, pointer: pointer)
                    #expect(layout.width <= room, "\(hover) \(room) \(layout.width)")
                    #expect(layout.slots.count == kinds.count && layout.bars.count == 2)
                    for (one, next) in zip(layout.slots, layout.slots.dropFirst()) {
                        #expect(one.start + one.width < next.start)
                    }
                    // Even on both sides, and nothing outside of the glass.
                    let (first, last) = try (#require(layout.bars.first), #require(layout.bars.last))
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
        #expect(DockLayout([], size: 50, room: 900, hover: .grow, pointer: 0).width == 0)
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
            [.app, .app, .widget(.clock)], size: 50, room: 2000, hover: .none, pointer: nil)
        for index in 0..<3 { #expect(layout.index(at: layout.slots[index].middle) == index) }
        #expect(layout.index(at: layout.slots[0].start + 52) == 0)
        #expect(layout.index(at: layout.slots[1].start - 2) == 1)
        #expect(layout.index(at: 5000) == nil)
        // Between the two pieces of glass there is nothing.
        #expect(layout.index(at: layout.bars[1].start - 4) == nil)
    }

    @Test func hiding() {
        #expect(DockHiding.never.isShown(isCovered: true, isWanted: false))
        #expect(!DockHiding.smart.isShown(isCovered: true, isWanted: false))
        #expect(DockHiding.smart.isShown(isCovered: false, isWanted: false))
        #expect(!DockHiding.always.isShown(isCovered: false, isWanted: false))
        for hiding in DockHiding.allCases { #expect(hiding.isShown(isCovered: true, isWanted: true)) }
    }

    @Test func moving() {
        let items = [app("a"), app("b"), app("c"), DockItem(.folder, path: "/f")]
        #expect(
            DockOrder.move(items, from: 0, to: 2).map(\.path)
                == [items[1], items[2], items[0], items[3]].map(\.path))
        #expect(DockOrder.move(items, from: 0, to: 3) == items)
        #expect(DockOrder.move(items, from: 7, to: 0) == items)
    }

    @Test func settingsStayReadable() throws {
        var settings = AppSettings()
        settings.dock.items = [app("a"), DockItem(.space)]
        settings.dock.widgets = [.timer]
        settings.dock.hiding = .always
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)) == settings)
        let odd =
            #"{"dock":{"isOn":true,"size":900,"hover":"spin","widgets":["clock","moon","clock"],"items":[{"kind":"app","path":"/a"},{"kind":"star"}]}}"#
        let read = try JSONDecoder().decode(AppSettings.self, from: Data(odd.utf8)).dock
        #expect(read.isOn && read.size == 88 && read.hover == .rise && read.widgets == [.clock])
        #expect(read.items == [DockItem(.app, path: "/a")])
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).dock
        #expect(!old.isOn && !old.hidesAppleDock && old.items == nil)
    }
}
