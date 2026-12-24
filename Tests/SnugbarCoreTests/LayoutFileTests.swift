import Foundation
import Testing

@testable import SnugbarCore

struct LayoutFileTests {
    private let home = "/Users/someone"

    private func roundTrip(_ layouts: [PadLayout], home other: String = "/Users/other") throws -> [PadLayout]
    {
        try LayoutFile.read(JSONEncoder().encode(LayoutFile(exporting: layouts, home: home)), home: other)
    }

    @Test func layoutsArriveWithNewIdentifiersAndWorkingLinks() throws {
        let second = PadLayout(name: "B")
        let first = PadLayout(
            name: "A", grid: .medium,
            zones: [Zone(name: "N", symbol: "star", action: .goToLayout(second.id), width: 2)])
        let result = try roundTrip([first, second])
        #expect(result.map(\.name) == ["A", "B"])
        #expect(result[0].grid == .medium)
        #expect(Set(result.map(\.id)).isDisjoint(with: [first.id, second.id]))
        #expect(
            result[0].zones[0]
                == Zone(name: "N", symbol: "star", action: .goToLayout(result[1].id), width: 2))
    }

    @Test func aLinkToALayoutThatIsNotInTheFileIsDropped() throws {
        let result = try roundTrip([PadLayout(name: "A", zones: [Zone(action: .goToLayout(UUID()))])])
        #expect(result[0].zones[0] == Zone())
    }

    @Test func filesFollowTheHomeFolderAndShortcutsTheirName() throws {
        let file = ZoneAction.openFile(path: "/Users/someone/Notes.txt")
        let layout = PadLayout(
            name: "A",
            zones: [
                Zone(action: file), Zone(action: .openFile(path: "/Users/someone-else/x")),
                Zone(action: .sequence([file, .runShortcut(id: "123", name: "Morning")])),
            ])
        let text = String(
            decoding: try JSONEncoder().encode(LayoutFile(exporting: [layout], home: home)), as: UTF8.self)
        #expect(!text.contains("someone\\/"))
        let zones = try roundTrip([layout])[0].zones
        #expect(zones[0].action == .openFile(path: "/Users/other/Notes.txt"))
        #expect(zones[1].action == .openFile(path: "/Users/someone-else/x"))
        #expect(
            zones[2].action
                == .sequence([
                    .openFile(path: "/Users/other/Notes.txt"), .runShortcut(id: "Morning", name: "Morning"),
                ]))
    }

    @Test func otherFilesAreRefused() {
        func problem(_ text: String) -> LayoutFile.Invalid? {
            do throws(LayoutFile.Invalid) {
                _ = try LayoutFile.read(Data(text.utf8), home: home)
                return nil
            } catch { return error }
        }
        #expect(problem("") == .notLayouts)
        #expect(problem(#"{"version":1,"layouts":[]}"#) == .notLayouts)
        #expect(problem(#"{"format":"snugbar-layouts","version":1,"layouts":[]}"#) == .notLayouts)
        #expect(problem(#"{"format":"snugbar-layouts","version":99,"pages":[]}"#) == .newerVersion)
        // The old name is still known.
        #expect(problem(#"{"format":"zonepad-layouts","version":99,"pages":[]}"#) == .newerVersion)
        #expect(problem(String(repeating: " ", count: LayoutFile.maxBytes + 1)) == .notLayouts)
    }

    @Test func importingNeverTakesAppsOrOverfills() throws {
        let safari = LinkedApp(bundleID: "com.apple.Safari", name: "Safari")
        let notes = LinkedApp(bundleID: "com.apple.Notes", name: "Notes")
        var config = try Configuration(layouts: [PadLayout(name: "Mine", apps: [safari])])
        config.addImported([PadLayout(name: "New", apps: [safari, notes])])
        #expect(config.layouts.map(\.apps) == [[safari], [notes]])
        let many = (0..<Configuration.maxLayouts).map { PadLayout(name: "\($0)") }
        #expect(!config.hasRoom(for: many.count))
        config.addImported(many)
        #expect(config.layouts.count == 2)
    }
}
