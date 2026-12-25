import AppKit
import SnugbarCore
import SwiftUI
import Testing

@testable import Snugbar

extension Dock {
    /// The place on the first screen.
    fileprivate var first: DockPlace { places[0] }
}

@MainActor
@Suite(.serialized)
struct DockTests {
    private static let screen = DockScreen(
        id: 1, frame: CGRect(x: 0, y: 0, width: 1710, height: 1107),
        free: CGRect(x: 0, y: 0, width: 1710, height: 1070))
    /// Settings of an invented Dock.
    private final class Values: @unchecked Sendable {
        var all: [String: Any] = [:]
        var restarts = 0
    }
    private let mac = TemporaryMac()
    private let store: ConfigStore
    private let values = Values()
    private let apple = FakeAppleDock()
    private let windows = FakeWindows()
    private let meetings = FakeMeetings()
    private var noteFile: URL { mac.data.appending(path: "Dock/note.txt") }
    private var note: DockNote { DockNote(file: noteFile) }

    init() { store = ConfigStore(file: mac.data.appending(path: "config.json")) }

    private var control: AppleDockSwitch {
        AppleDockSwitch(
            file: mac.data.appending(path: "Dock/before.json"), read: { [values] in values.all[$0] },
            write: { [values] in values.all[$0] = $1 }, restart: { [values] in values.restarts += 1 })
    }

    private func make(
        programs: [DockTile.Program] = [], now: @escaping () -> Date = { .now },
        screens: @escaping () -> [DockScreen] = { [Self.screen] },
        ring: @escaping () -> Void = {}
    ) -> Dock {
        let dock = Dock(
            settings: store, tools: nil, apple: apple, power: FakePower(), windows: windows,
            programs: { programs }, now: now,
            screens: screens, showsWindow: false, removed: mac.removedByHand, home: mac.home, note: note,
            meetings: { [meetings] in meetings },
            readsTrash: { false },
            ring: ring)
        dock.settingsChanged()
        return dock
    }

    // MARK: Apple's Dock

    @Test func theDockComesBackAsItWas() {
        for before in [[:], ["autohide": true], ["autohide": false, "autohide-delay": 0.15]]
            as [[String: Any]]
        {
            values.all = before
            #expect(control.hide(from: .bottom) && control.isHidden)
            #expect(
                values.all["autohide"] as? Bool == true && values.all["autohide-delay"] as? Double == 1000)
            // Twice, as after a crash: our own values are not taken for the user's.
            #expect(control.hide(from: .bottom))
            control.giveBack()
            #expect(values.all as NSDictionary == before as NSDictionary)
            #expect(!control.isHidden)
            let restarts = values.restarts
            control.giveBack()
            #expect(values.restarts == restarts)
        }
        // The file is gone but our values are still there.
        values.all = ["autohide": true, "autohide-delay": 1000.0]
        #expect(control.hide(from: .bottom))
        control.giveBack()
        #expect(values.all.isEmpty)
    }

    @Test func theMacsDockWaitsAtAnotherEdge() throws {
        func edge() -> String? { values.all["orientation"] as? String }
        // Ours goes around, and the Mac's always makes room.
        #expect(control.hide(from: .bottom) && edge() == "right")
        #expect(control.hide(from: .right) && edge() == "bottom")
        #expect(control.hide(from: .left) && edge() == "bottom")
        let restarts = values.restarts
        #expect(control.hide(from: .left) && values.restarts == restarts)
        control.giveBack()
        #expect(values.all.isEmpty)
        // One that isn't in the way stays, also when the user moves it meanwhile.
        values.all = ["orientation": "left"]
        #expect(control.hide(from: .bottom) && edge() == "left")
        control.giveBack()
        #expect(values.all as NSDictionary == ["orientation": "left"])
        #expect(control.hide(from: .left) && edge() == "right")
        control.giveBack()
        #expect(edge() == "left")
        // Hidden by an older version, which didn't move it.
        values.all = ["autohide": true, "autohide-delay": 1000.0, "orientation": "bottom"]
        let file = mac.data.path(percentEncoded: false) + "/Dock/before.json"
        try mac.write(file, Data(#"{"hides":false}"#.utf8))
        #expect(control.hide(from: .bottom) && edge() == "right")
        control.giveBack()
        #expect(values.all as NSDictionary == ["autohide": false, "orientation": "bottom"])
        // A damaged file: what can't be put back isn't changed.
        values.all = ["autohide": true, "autohide-delay": 1000.0]
        try mac.write(file, Data("x".utf8))
        #expect(control.hide(from: .bottom) && edge() == nil)
        control.giveBack()
        #expect(values.all.isEmpty)
    }

    @Test func theDockCanComeInFullScreen() {
        let panel = DockPanel()
        #expect(panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]))
        #expect(!panel.collectionBehavior.contains(.fullScreenNone))
    }

    @Test func fullScreenIsReadPerScreen() {
        func space(_ id: String, _ type: Int) -> [String: Any] {
            ["Display Identifier": id, "Current Space": ["type": type]]
        }
        #expect(
            FullScreen.read([space("A", 4), space("B", 0)], names: ["B", "A", nil]) == [false, true, false])
        // One space for all screens.
        #expect(FullScreen.read([space("Main", 4)], names: ["A", "B"]) == [true, true])
        #expect(FullScreen.read([[:], ["Display Identifier": "A"]], names: ["A"]) == [false])
        #expect(FullScreen.isOn([CGMainDisplayID(), 0]).count == 2)
    }

    @Test func withoutAWayBackNothingIsHidden() throws {
        try mac.write(mac.data.path(percentEncoded: false) + "/Dock")
        #expect(!control.hide(from: .bottom))
        #expect(values.all.isEmpty && values.restarts == 0)
    }

    @Test func theGuardGivesBackAfterACrash() {
        values.all = ["autohide-delay": 0.15]
        #expect(control.hide(from: .bottom))
        var turns = 0
        control.wait(every: 0.001) {
            turns += 1
            return turns < 5
        }
        #expect(turns == 5 && !control.isHidden && values.all["autohide"] == nil)
        // Nothing to guard: it ends without a change.
        let restarts = values.restarts
        control.wait(every: 0.001) { true }
        #expect(values.restarts == restarts)
    }

    @Test func theMacsDockStaysHiddenDuringAnUpdate() throws {
        values.all = ["autohide-delay": 0.15]
        #expect(control.hide(from: .bottom))
        let restarts = values.restarts
        control.handOver()
        // The guard of the old version waits, and leaves when the new one is in charge.
        var turns = 0
        let owner = mac.data.appending(path: "Dock/owner")
        control.wait(every: 0.001, for: 1) {
            turns += 1
            if turns == 5 { try? Data(String(getppid()).utf8).write(to: owner) }
            return false
        }
        #expect(turns == 5 && control.isHidden && values.restarts == restarts)
        // The new one finds it hidden and doesn't start the Mac's Dock again.
        #expect(control.hide(from: .bottom) && values.restarts == restarts)
        // When it ends without giving back, its own guard does it.
        control.wait(every: 0.001) { false }
        #expect(!control.isHidden && values.all["autohide-delay"] as? Double == 0.15)
        // One in charge that is gone doesn't count, whoever the guard belongs to.
        #expect(control.hide(from: .bottom))
        try Data("99999999".utf8).write(to: owner)
        control.wait(every: 0.001, for: 1) { false }
        #expect(!control.isHidden)
        // The new version never comes.
        #expect(control.hide(from: .bottom))
        control.handOver()
        control.wait(every: 0.001, for: 1, longest: 0.01) { false }
        #expect(!control.isHidden && !mac.exists(Files.plain(owner)))
    }

    @Test func hidingFollowsTheSwitch() {
        store.edit { $0.settings.dock.hidesAppleDock = true }
        let dock = make()
        #expect(apple.isHidden && apple.side == .bottom)
        store.edit { $0.settings.dock.side = .right }
        dock.settingsChanged()
        #expect(apple.side == .right)
        store.edit { $0.settings.dock.hidesAppleDock = false }
        dock.settingsChanged()
        #expect(!apple.isHidden)
        store.edit { $0.settings.dock.hidesAppleDock = true }
        dock.settingsChanged()
        dock.stop()
        #expect(!apple.isHidden)
        apple.refuses = true
        let second = make()
        #expect(second.hasFailed && !store.settings.dock.hidesAppleDock)
        second.stop()
    }

    // MARK: Items

    private func place(_ id: String, _ dock: Dock) -> Int? { dock.items.firstIndex { $0.bundleID == id } }

    @Test func startsWithTheAppsOfTheMac() throws {
        let dock = make()
        #expect(
            dock.items.map(\.kind) == [.app, .app, .app, .line, .folder, .trash, .split]
                + DockItem.startWidgets.map { _ in .widget })
        #expect(dock.items[4].folder == DockFolder())
        let calendar = apple.kept[0]
        dock.remove(at: try #require(place("com.apple.iCal", dock)))
        #expect(!dock.tiles.contains { $0.bundleID == "com.apple.iCal" })
        let count = dock.items.count
        // These stay.
        dock.remove(at: 0)
        dock.remove(at: try #require(dock.items.firstIndex { $0.kind == .trash }))
        #expect(dock.items.count == count)
        apple.kept = []
        // Read only once.
        dock.settingsChanged()
        #expect(dock.items.count == count)
        dock.keep(calendar)
        dock.keep(calendar)
        #expect(dock.items.count == count + 1 && place("com.apple.iCal", dock) == 2)
        dock.stop()
    }

    @Test func draggingMovesAnythingAnywhere() throws {
        let extra = DockTile.Program(bundleID: "extra", path: "/Applications/Extra.app")
        let dock = make(programs: [extra])
        func drag(_ id: String, to x: CGFloat, isFar: Bool = false) throws {
            let index = try #require(dock.tiles.firstIndex { $0.id == id })
            dock.first.drag(id, by: x - dock.first.layout.slots[index].middle)
            #expect(dock.first.mark != nil)
            dock.first.drop(isFar: isFar)
            #expect(dock.first.dragged == nil && dock.first.mark == nil)
        }
        // The clock to the front, an app to the widgets.
        try drag("widget clock", to: dock.first.layout.bars[0].slot.start)
        #expect(dock.items.first?.widget == .clock)
        try drag("com.apple.Notes", to: dock.first.layout.bars[1].slot.end)
        #expect(dock.tiles.last?.bundleID == "com.apple.Notes")
        // The running app stays beside Finder.
        #expect(
            dock.first.layout.bars[0].tiles.contains(try #require(dock.tiles.firstIndex { $0.id == "extra" }))
        )
        // A third and a fourth piece.
        dock.add(DockItem(.split))
        dock.add(DockItem(.split), before: 1)
        #expect(dock.first.layout.bars.count == 4 && dock.first.layout.bars[3].tiles.isEmpty)
        try drag("trash", to: dock.first.layout.bars[3].slot.middle)
        #expect(dock.items.last?.kind == .trash)
        #expect(place("extra", dock) == nil)
        try drag("extra", to: dock.first.layout.bars[0].slot.start)
        #expect(place("extra", dock) == 0)
        try drag("extra", to: 0, isFar: true)
        #expect(place("extra", dock) == nil)
        // Finder can't be thrown out.
        try drag(DockTile.finder, to: 0, isFar: true)
        #expect(place(DockTile.finder, dock) != nil)
        dock.readAppleDock()
        #expect(dock.first.layout.bars.count == 2 && dock.items.count { $0.kind == .widget } == 5)
        dock.stop()
    }

    @Test func droppedFiles() throws {
        let dock = make()
        try mac.write(mac.home + "/Tool.app/Contents/x")
        try mac.write(mac.home + "/Folder/x")
        try mac.write(mac.home + "/letter.txt")
        func url(_ name: String) -> URL { URL(filePath: mac.home + "/" + name) }
        let finder = dock.tiles[0]
        let calendar = dock.tiles[1]
        let end = dock.first.layout.bars[1].slot.end
        let keepsApp = try #require(
            dock.first.takes([url("Tool.app")], on: finder, at: dock.first.layout.slots[0].start))
        keepsApp.act()
        #expect(dock.items.first?.path.hasSuffix("/Tool.app") == true)
        let keepsFolder = try #require(dock.first.takes([url("Folder")], on: nil, at: end))
        keepsFolder.act()
        #expect(dock.tiles.last?.kind == .folder)
        #expect(dock.items.last { $0.kind == .folder }?.folder == DockFolder())
        #expect(dock.first.takes([url("letter.txt")], on: nil, at: 0) == nil)
        #expect(dock.first.takes([url("letter.txt")], on: finder, at: 0) == nil)
        #expect(dock.first.takes([url("letter.txt")], on: calendar, at: 0) != nil)
        #expect(dock.first.takes([], on: calendar, at: 0) == nil)
        dock.stop()
    }

    @Test func aFolderTakesFilesAndGivesThemBack() async throws {
        let (box, desk) = (mac.home + "/Things/Box", mac.home + "/Desktop")
        for file in ["\(box)/letter.txt", "\(desk)/letter.txt", "\(desk)/list.txt", "\(desk)/Plans/a"] {
            try mac.write(file, Data(file.utf8))
        }
        store.edit { $0.settings.dock.items = [.finder, DockItem(.folder, path: box), DockItem(.trash)] }
        let dock = make()
        let place = dock.first
        let index = try #require(dock.tiles.firstIndex { $0.kind == .folder })
        let (tile, slot) = (dock.tiles[index], place.layout.slots[index])
        func url(_ name: String) -> URL { URL(filePath: desk + "/" + name) }
        // Plain files anywhere on the icon. A folder in the middle goes in, at the side it gets a place beside it.
        let files = try #require(place.takes([url("letter.txt"), url("list.txt")], on: tile, at: slot.start))
        #expect(files.target == .tile(tile.id) && files.operation == .move)
        #expect(files.title == "Move to Box")
        #expect(place.takes([url("Plans")], on: tile, at: slot.middle)?.target == .tile(tile.id))
        #expect(place.takes([url("Plans")], on: tile, at: slot.start)?.target == .gap)
        #expect(
            place.takes([URL(filePath: "/System/Applications/Notes.app")], on: tile, at: slot.middle)?.target
                == .gap)
        // The mark and the frame follow.
        place.show(files, at: slot.middle)
        #expect(place.landing?.target == .tile(tile.id) && place.mark == nil)
        place.show(place.takes([url("Plans")], on: tile, at: slot.start), at: slot.start)
        #expect(place.mark != nil)
        place.show(nil, at: 0)
        #expect(place.landing == nil && place.mark == nil)

        let drop = try #require(
            DroppedFiles([url("letter.txt"), url("list.txt")], to: box, offers: .every, paths: dock.paths))
        #expect(await dock.place(drop, in: tile))
        // The one that was there is not replaced.
        #expect(try String(contentsOfFile: box + "/letter.txt", encoding: .utf8) == box + "/letter.txt")
        #expect(try String(contentsOfFile: box + "/letter 2.txt", encoding: .utf8) == desk + "/letter.txt")
        #expect(!mac.exists(desk + "/letter.txt") && mac.exists(box + "/list.txt"))
        #expect(dock.lastDrop(in: tile) == "2 files")
        #expect(await dock.putBackDrop(in: tile))
        #expect(mac.exists(desk + "/letter.txt") && mac.exists(desk + "/list.txt"))
        #expect(!mac.exists(box + "/letter 2.txt") && dock.lastDrop(in: tile) == nil)

        // Its old place was taken: it stays, and nothing is replaced.
        let one = try #require(DroppedFiles([url("list.txt")], to: box, offers: .every, paths: dock.paths))
        #expect(await dock.place(one, in: tile))
        #expect(dock.lastDrop(in: tile) == "list.txt")
        try mac.write(desk + "/list.txt", Data("new".utf8))
        #expect(await dock.putBackDrop(in: tile) == false)
        #expect(try String(contentsOfFile: desk + "/list.txt", encoding: .utf8) == "new")
        #expect(mac.exists(box + "/list.txt"))
        dock.stop()
    }

    @Test func whatAFolderDoesWithAFile() async throws {
        let (box, desk) = (mac.home + "/Things/Box", mac.home + "/Desktop")
        try mac.write(box + "/inside.txt")
        try mac.write(box + "/Deep/x")
        try mac.write(desk + "/a.txt")
        try mac.write(mac.home + "/.ssh/key")
        try mac.write(mac.home + "/Documents/x")
        // Outside of the home folder, as a picture that an app offers.
        try mac.write(mac.root + "/shot.png")
        let paths = SafePaths(home: mac.home)
        func drop(_ path: String, _ offers: NSDragOperation = .every) -> DroppedFiles? {
            DroppedFiles([URL(filePath: path)], to: box, offers: offers, paths: paths)
        }
        #expect(drop(desk + "/a.txt")?.verb == .move)
        // Option, Command, and an app that only gives copies.
        #expect(drop(desk + "/a.txt", .copy)?.verb == .copy)
        #expect(drop(desk + "/a.txt", .generic)?.verb == .move)
        #expect(drop(desk + "/a.txt", .link) == nil)
        // Already there: only a copy makes sense.
        #expect(drop(box + "/inside.txt") == nil && drop(box + "/inside.txt", .copy)?.verb == .copy)
        // Into itself, the folders of macOS, and what isn't there.
        for path in [
            box, mac.home + "/Things", mac.home + "/Documents", mac.home + "/.ssh", mac.home, desk + "/none",
        ] {
            #expect(drop(path) == nil && drop(path, .copy) == nil, "\(path)")
        }
        // What may not be moved can still be copied.
        #expect(drop(mac.home + "/.ssh/key")?.verb == .copy && drop(mac.root + "/shot.png")?.verb == .copy)
        #expect(
            DroppedFiles([URL(filePath: desk + "/a.txt")], to: box + "/gone", offers: .every, paths: paths)
                == nil)
        #expect(
            DroppedFiles(
                [URL(filePath: desk + "/a.txt")], to: box + "/inside.txt", offers: .every, paths: paths)
                == nil)

        // A copy leaves the first one, and nothing half done beside it.
        let copied = await drop(desk + "/a.txt", .copy)?.run()
        #expect(copied?.failed == 0 && copied?.moved.isEmpty == true)
        #expect(mac.exists(desk + "/a.txt"))
        #expect(Files.names(in: box).sorted() == ["Deep", "a.txt", "inside.txt"])
        // A folder that takes nothing: all stays, and we say why.
        let late = try #require(drop(desk + "/a.txt"))
        chmod(box, 0o555)
        defer { chmod(box, 0o755) }
        let refused = await late.run()
        #expect(refused.failed == 1 && refused.isRefused && mac.exists(desk + "/a.txt"))
    }

    /// With SNUGBAR_DISK as a folder on another disk, best one with exFAT.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNUGBAR_DISK"] != nil))
    func filesGoToAnotherDiskAndBack() async throws {
        let disk = try #require(ProcessInfo.processInfo.environment["SNUGBAR_DISK"]) + "/" + UUID().uuidString
        for folder in ["/In", "/Out"] {
            try FileManager.default.createDirectory(atPath: disk + folder, withIntermediateDirectories: true)
        }
        defer { try? FileManager.default.removeItem(atPath: disk) }
        let paths = SafePaths(home: mac.home)
        func drop(_ path: String, to folder: String, _ offers: NSDragOperation = .every) throws
            -> DroppedFiles
        {
            try #require(DroppedFiles([URL(filePath: path)], to: folder, offers: offers, paths: paths))
        }
        let letter = mac.home + "/Desktop/letter.txt"
        try mac.write(letter)
        // There, twice.
        for _ in 0..<2 {
            let there = try drop(letter, to: disk + "/In")
            let result = await there.run()
            #expect(there.verb == .copy && result.failed == 0)
        }
        #expect(mac.exists(letter))
        let names = Files.names(in: disk + "/In").filter { !$0.hasPrefix("._") }.sorted()
        #expect(names == ["letter 2.txt", "letter.txt"])
        // Within that disk, and back to this one.
        try mac.write(disk + "/Out/letter.txt", Data("other".utf8))
        let within = try drop(disk + "/In/letter.txt", to: disk + "/Out")
        let moved = await within.run()
        #expect(within.verb == .copy || moved.moved.first?.to.hasSuffix("/Out/letter 2.txt") == true)
        #expect(moved.failed == 0)
        #expect(try String(contentsOfFile: disk + "/Out/letter.txt", encoding: .utf8) == "other")
        let back = try drop(disk + "/Out/letter.txt", to: mac.home + "/Desktop")
        #expect(back.verb == .copy)
        #expect(await back.run().failed == 0)
        #expect(mac.exists(mac.home + "/Desktop/letter 2.txt"))
    }

    @Test func theTrashTakesFilesAndGivesThemBack() async throws {
        let dock = make()
        let letter = mac.home + "/letter.txt"
        try mac.write(letter)
        try mac.write(mac.home + "/.ssh/key")
        let isDone = await dock.trash([URL(filePath: letter)])
        #expect(isDone && FileMark(letter) == nil)
        #expect(dock.removed.groups.first?.title == "letter.txt")
        let isRefused = await dock.trash([URL(filePath: mac.home + "/.ssh/key"), URL(filePath: mac.home)])
        #expect(!isRefused && FileMark(mac.home + "/.ssh/key") != nil)
        let id = try #require(dock.removed.groups.first?.id)
        let isBack = await dock.removed.putBack(id)
        #expect(isBack && FileMark(letter) != nil)
        dock.stop()
    }

    @Test func theTrashSoundsSwallowsAndEjects() async throws {
        store.edit {
            $0.settings.dock.items = [.finder, DockItem(.folder, path: mac.home), DockItem(.trash)]
        }
        var (sounds, ejected): ([DockSound], [String]) = ([], [])
        let dock = Dock(
            settings: store, tools: nil, apple: apple, power: FakePower(), windows: windows, programs: { [] },
            screens: { [Self.screen] }, showsWindow: false, removed: mac.removedByHand, home: mac.home,
            note: note,
            meetings: { [meetings] in meetings }, readsTrash: { false },
            isDisk: { $0.path.hasPrefix("/Volumes/") },
            eject: {
                ejected.append($0.lastPathComponent)
                return true
            }, sound: { sounds.append($0) }, ring: {})
        dock.settingsChanged()
        let trash = try #require(dock.tiles.first { $0.kind == .trash })
        try mac.write(mac.home + "/letter.txt")
        await dock.trash([URL(filePath: mac.home + "/letter.txt")])
        #expect(sounds == [.trash] && dock.swallowed[trash.id] == 1)
        // Refused: no sound, as nothing went.
        await dock.trash([URL(filePath: mac.home)])
        #expect(sounds == [.trash] && dock.swallowed[trash.id] == 1)
        let disk = URL(filePath: "/Volumes/Stick")
        let drop = try #require(dock.first.takes([disk], on: trash, at: 0))
        #expect(drop.title == Strings.dockEject && drop.symbol != nil)
        drop.act()
        await wait { !ejected.isEmpty }
        #expect(ejected == ["Stick"] && dock.removed.groups.count == 1)
        // A disk together with a file isn't ejected.
        let both = dock.first.takes([disk, URL(filePath: mac.home + "/a")], on: trash, at: 0)
        #expect(both?.symbol == nil && both?.title == Strings.dockDropTrash)
        for sound in [DockSound.trash, .takeOut] {
            #expect(FileManager.default.fileExists(atPath: Files.plain(sound.file)))
        }
        // The disk that macOS runs from is never ejected.
        #expect(!DockDisk.isDisk(URL(filePath: "/")) && !DockDisk.isDisk(URL(filePath: mac.home)))
        dock.stop()
    }

    @Test func aFinishedDownloadMakesItsFolderJump() async throws {
        let box = mac.home + "/Downloads"
        try mac.write(box + "/film.mp4")
        store.edit { $0.settings.dock.items = [.finder, DockItem(.folder, path: box), DockItem(.trash)] }
        let dock = make()
        let tile = try #require(dock.tiles.first { $0.kind == .folder })
        dock.downloadFinished(mac.home + "/Desktop/film.mp4")
        #expect(dock.starting.isEmpty)
        dock.downloadFinished(box + "/film.mp4")
        #expect(dock.starting == [tile.id])
        await wait { dock.starting.isEmpty }
        #expect(dock.starting.isEmpty)
        dock.stop()
    }

    @Test func anAppInTheTrashTellsTheUninstaller() async throws {
        store.edit {
            $0.settings.uninstaller.isOn = true
            $0.settings.dock.items = [.finder, DockItem(.trash)]
        }
        // Not in a watched folder, and nobody would notice for a long time.
        let app = mac.home + "/Downloads/Draw.app"
        try FileManager.default.createDirectory(
            atPath: mac.home + "/Downloads", withIntermediateDirectories: true)
        try mac.addApp("Draw", "com.maker.draw")
        try mac.write(mac.home + "/Library/Caches/com.maker.draw/a", Data(count: 5000))
        try FileManager.default.moveItem(atPath: mac.apps + "/Draw.app", toPath: app)
        var offered: [String] = []
        var around = mac.uninstaller()
        around.patience = .seconds(600)
        around.trashPatience = .seconds(600)
        around.offer = { app, _, _ in offered.append(app.name) }
        let host = ToolHost(
            settings: store, make: { [around] _, settings in Uninstaller(settings: settings, around: around) }
        )
        host.start()
        await wait { host.uninstaller != nil }
        let dock = Dock(
            settings: store, tools: host, apple: apple, power: FakePower(), windows: windows,
            programs: { [] },
            screens: { [Self.screen] }, showsWindow: false, removed: mac.removedByHand, home: mac.home,
            note: note,
            meetings: { [meetings] in meetings }, readsTrash: { false }, ring: {})
        dock.settingsChanged()
        #expect(await dock.trash([URL(filePath: app)]))
        await wait { !offered.isEmpty }
        #expect(offered == ["Draw"])
        dock.stop()
        host.stop()
    }

    @Test func aFullTrashIsSeenWithoutReadingIt() throws {
        #expect(!FinderTrash.isFull(mac.trashFolder) && !FinderTrash.isFull(mac.base + "/none"))
        try mac.write(mac.trashFolder + "/.DS_Store")
        #expect(!FinderTrash.isFull(mac.trashFolder))
        try mac.write(mac.trashFolder + "/a")
        #expect(FinderTrash.isFull(mac.trashFolder))
    }

    @Test func theCalendarIsReadOnlyForItsWidget() async throws {
        var time = Date(timeIntervalSince1970: 1_800_000_000)
        let dock = make(now: { time })
        #expect(meetings.reads == 0)
        dock.add(DockItem(.widget, widget: .meeting))
        // Not allowed yet: nothing is read, and nobody is asked.
        #expect(meetings.reads == 0 && meetings.asks == 0 && dock.meetingAccess == .notAsked)
        await dock.askForCalendar()
        #expect(meetings.asks == 1 && meetings.reads == 1 && dock.meeting?.title == "Weekly plan")
        dock.refresh()
        #expect(meetings.reads == 1)
        time += 61
        dock.refresh()
        #expect(meetings.reads == 2)
        // Taken out: it is forgotten.
        dock.remove(at: try #require(dock.items.firstIndex { $0.widget == .meeting }))
        time += 61
        dock.refresh()
        #expect(meetings.reads == 2 && dock.meeting == nil)
        dock.stop()
    }

    @Test func meetingsSayWhen() {
        let now = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: .now) ?? .now
        func text(_ minutes: Double) -> String {
            let start = now.addingTimeInterval(minutes * 60)
            return Strings.meetingWhen(
                Meeting(title: "", start: start, end: start.addingTimeInterval(3600), link: nil), at: now)
        }
        #expect(text(-5) == "Now" && text(12) == "In 12 min" && text(60) == "In 60 min")
        #expect(text(120) == now.addingTimeInterval(7200).formatted(.dateTime.hour().minute()))
        #expect(text(23 * 60) != text(24 * 60) && text(23 * 60).count > text(120).count)
    }

    @Test func theNoteStays() async throws {
        let dock = make()
        dock.note.text = "x"
        dock.note.text = ""
        dock.add(DockItem(.widget, widget: .notes))
        dock.note.text = "\n  Milk \nBread"
        #expect(dock.note.firstLine == "Milk")
        // The end doesn't wait for the pause after the last key.
        dock.stop()
        dock.forget()
        #expect(try String(contentsOf: noteFile, encoding: .utf8) == "\n  Milk \nBread")
        let again = note
        again.load()
        #expect(again.firstLine == "Milk" && !again.hasFailed)
        again.text = "Eggs"
        for _ in 0..<100 where (try? String(contentsOf: noteFile, encoding: .utf8)) != "Eggs" {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(try String(contentsOf: noteFile, encoding: .utf8) == "Eggs")
        // One that can't be read is never replaced.
        let broken = Data([0xFF, 0xFE, 0x00, 0xD8])
        try broken.write(to: noteFile)
        let other = note
        other.load()
        other.text = "New"
        other.save()
        #expect(other.hasFailed)
        #expect(try Data(contentsOf: noteFile) == broken)
    }

    @Test func aCopyIsUsedFromTheDock() async {
        let tools = ToolHost.standIns(settings: store)
        let copies = FakeCopies()
        tools.copies = copies
        let dock = Dock(
            settings: store, tools: tools, apple: apple, power: FakePower(), windows: windows,
            programs: { [] }, showsWindow: false, removed: mac.removedByHand, home: mac.home, note: note,
            meetings: { [meetings] in meetings }, readsTrash: { false }, ring: {})
        dock.settingsChanged()
        dock.use(FakeCopies.all[1])
        await wait { !copies.used.isEmpty }
        #expect(copies.used == [2])
        dock.openHistory()
        #expect(copies.opened == 1)
        dock.stop()
    }

    @Test func widgetsWaitForTheirTool() {
        store.edit {
            $0.settings.dock.items = [
                .finder, DockItem(.trash), DockItem(.widget, widget: .clock),
                DockItem(.widget, widget: .awake),
            ]
        }
        let dock = make()
        #expect(dock.tiles.last?.kind == .widget(.clock))
        store.edit { $0.settings.awake.isOn = true }
        dock.settingsChanged()
        #expect(dock.tiles.last?.kind == .widget(.awake))
        dock.stop()
    }

    @Test func eachIconChoosesItsPlace() throws {
        let dock = make()
        let clock = try #require(dock.items.firstIndex { $0.widget == .clock })
        #expect(dock.barTiles.isEmpty)
        dock.show(at: clock, in: .both)
        #expect(
            dock.barTiles.map(\.id) == ["widget clock"] && dock.tiles.contains { $0.id == "widget clock" })
        dock.show(at: clock, in: .menuBar)
        #expect(dock.barTiles.count == 1 && !dock.tiles.contains { $0.id == "widget clock" })
        dock.show(at: clock, in: .dock)
        #expect(dock.barTiles.isEmpty)
        dock.stop()
    }

    @Test func pointerAndTimer() {
        var time = Date.now
        var rings = 0
        let dock = make(now: { time }, ring: { rings += 1 })
        dock.first.point(at: 0)
        #expect(dock.first.isWanted && dock.first.hovered != nil)
        dock.first.point(at: nil)
        #expect(!dock.first.isWanted && dock.first.hovered == nil)
        dock.startCountdown(minutes: 1)
        dock.checkCountdown()
        #expect(rings == 0)
        time += 61
        dock.checkCountdown()
        dock.checkCountdown()
        #expect(rings == 1 && !dock.countdown.isRunning)
        dock.stop()
    }

    @Test func filesOfAFolderInOrder() throws {
        let folder = mac.home + "/many"
        #expect(DockFiles.list(folder, order: .name, most: 5) == nil)
        for (index, name) in ["b10.txt", "b9.txt", "a.png"].enumerated() {
            try mac.write(folder + "/" + name)
            let date = Date(timeIntervalSince1970: Double(1000 + index))
            try FileManager.default.setAttributes(
                [.modificationDate: date, .creationDate: date], ofItemAtPath: folder + "/" + name)
        }
        try mac.write(folder + "/.hidden")
        func names(_ order: DockFolder.Order, _ most: Int = 9) -> [String]? {
            DockFiles.list(folder, order: order, most: most)?.files.map(\.lastPathComponent)
        }
        #expect(names(.name) == ["a.png", "b9.txt", "b10.txt"])
        #expect(names(.changed) == ["a.png", "b9.txt", "b10.txt"] && names(.made) == names(.changed))
        #expect(names(.added)?.count == 3 && names(.kind)?.count == 3)
        #expect(names(.name, 1) == ["a.png"] && DockFiles.list(folder, order: .name, most: 1)?.count == 3)
    }

    @Test func monthsBeginOnTheRightDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        // 1 December 2026 is a Tuesday.
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 25)))
        for (first, empty) in [(1, 2), (2, 1), (3, 0), (4, 6)] {
            calendar.firstWeekday = first
            let days = MonthView.days(of: day, calendar: calendar)
            #expect(days.prefix { $0 == nil }.count == empty && days.count == empty + 31 && days.last == 31)
        }
    }

    private static let notes = "/System/Applications/Notes.app"
    private func window(_ id: UInt32, _ title: String, isMinimized: Bool = false, app: String = notes)
        -> AppWindow
    {
        AppWindow(
            id: id, process: 1, app: app, title: title, size: CGSize(width: 800, height: 480),
            isMinimized: isMinimized)
    }
    private static let running = [
        DockTile.Program(bundleID: "com.apple.Notes", path: notes),
        DockTile.Program(bundleID: "com.apple.iCal", path: "/System/Applications/Calendar.app"),
    ]
    private func wait(until done: () -> Bool) async {
        for _ in 0..<400 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func minimisedWindowsLieBesideTheTrash() async throws {
        windows.all = [window(1, "One", isMinimized: true), window(2, "Two"), window(3, "Three")]
        let dock = make(programs: Self.running)
        func shown() -> [String] { dock.tiles.filter { $0.id.hasPrefix("window") }.map(\.title) }
        await wait { shown() == ["One"] }
        #expect(shown() == ["One"])
        let trash = try #require(dock.tiles.firstIndex { $0.kind == .trash })
        #expect(dock.tiles[trash - 1].id == "window 1")
        // Told by the app, and the older one keeps its place.
        windows.minimize(3, true)
        await wait { shown().count == 2 }
        #expect(shown() == ["One", "Three"])
        // It can't be dragged out or into the kept items.
        let count = dock.items.count
        dock.first.drag("window 1", by: -200)
        dock.first.drop(isFar: false)
        dock.first.drag("window 1", by: 0)
        dock.first.drop(isFar: true)
        #expect(dock.items.count == count && shown().count == 2)
        // A click brings it back.
        dock.click(try #require(dock.tiles.first { $0.id == "window 1" }))
        await wait { shown() == ["Three"] }
        #expect(shown() == ["Three"])
        store.edit { $0.settings.dock.showsMinimized = false }
        dock.settingsChanged()
        #expect(shown().isEmpty && !windows.isFollowed)
        dock.stop()
    }

    @Test func windowsOfAnApp() async throws {
        windows.all = [window(1, "One", isMinimized: true), window(2, "Two")]
        let dock = make(programs: Self.running)
        let notes = try #require(dock.tiles.first { $0.bundleID == "com.apple.Notes" })
        let found = await dock.windows(of: notes)
        #expect(found.map(\.id) == [2, 1])
        await dock.takePictures(of: found, app: Self.notes)
        #expect(dock.windowPictures.keys.sorted() == [2])
        // One that is minimised keeps the last picture, and it goes with its window.
        windows.minimize(2, true)
        await wait { dock.minimized.count == 2 }
        await dock.takePictures(of: windows.all, app: Self.notes)
        #expect(dock.windowPictures.keys.sorted() == [2])
        // Pictures of another app stay.
        let other = "/System/Applications/Calendar.app"
        await dock.takePictures(of: [window(9, "Nine", app: other)], app: other)
        await dock.end(try #require(dock.window(2)))
        await wait { dock.minimized.count == 1 }
        await dock.takePictures(of: windows.all, app: Self.notes)
        #expect(dock.windowPictures.keys.sorted() == [9])
        // Never more than a few.
        await dock.takePictures(of: (100..<200).map { window($0, "W") }, app: Self.notes)
        #expect(dock.windowPictures.count == 40 && dock.windowPictures[199] != nil)
        store.edit { $0.settings.dock.showsPreviews = false }
        let none = await dock.windows(of: notes)
        dock.settingsChanged()
        #expect(none.isEmpty && dock.windowPictures.isEmpty)
        dock.stop()
        #expect(!windows.isFollowed && dock.windowPictures.isEmpty)
    }

    @Test func anAppInFrontIsRememberedNowAndThen() async {
        var time = Date.now
        windows.all = [window(1, "One")]
        let dock = make(programs: Self.running, now: { time })
        dock.rememberWindows(of: Self.notes)
        await wait { windows.pictured.count == 1 }
        #expect(windows.pictured == [1])
        dock.rememberWindows(of: Self.notes)
        try? await Task.sleep(for: .seconds(1.1))
        #expect(windows.pictured.count == 1)
        time += 11
        // Only passing by.
        dock.rememberWindows(of: Self.notes)
        dock.rememberWindows(of: "/other")
        try? await Task.sleep(for: .seconds(1.1))
        #expect(windows.pictured.count == 1)
        windows.canTakePictures = false
        dock.rememberWindows(of: Self.notes)
        try? await Task.sleep(for: .seconds(1.1))
        #expect(windows.pictured.count == 1)
        dock.stop()
    }

    /// With real windows.
    @Test func cardsOpenGrowAndClose() async throws {
        store.edit {
            $0.settings.stats.isOn = true
            $0.settings.dock.items = [
                .finder, DockItem(.trash), DockItem(.widget, widget: .timer),
                DockItem(.widget, widget: .activity),
            ]
        }
        let tools = ToolHost.standIns(settings: store)
        tools.start()
        defer { tools.stop() }
        let dock = Dock(
            settings: store, tools: tools, apple: apple, power: FakePower(), windows: windows,
            programs: { [] },
            removed: mac.removedByHand, home: mac.home, note: note, meetings: { [meetings] in meetings },
            readsTrash: { false }, ring: {})
        dock.settingsChanged()
        func card() -> DockPanel? {
            NSApplication.shared.windows.lazy.compactMap { $0 as? DockPanel }.first {
                $0.canBecomeKey && $0.isVisible
            }
        }
        let timer = try #require(dock.tiles.first { $0.kind == .widget(.timer) })
        dock.click(timer)
        let first = try #require(card())
        let (height, floor) = (first.frame.height, first.frame.minY)
        #expect(height > 100 && dock.first.isHeld)
        // Pause and stop appear.
        dock.startCountdown(minutes: 5)
        await wait { first.frame.height > height }
        #expect(first.frame.height > height, "\(first.frame.height) \(height)")
        #expect(first.frame.minY == floor, "\(first.frame.minY) \(floor)")
        first.cancelOperation(nil)
        #expect(card() == nil && !dock.first.isHeld)
        dock.click(timer)
        dock.click(timer)
        #expect(card() == nil)

        let activity = try #require(dock.tiles.first { $0.kind == .widget(.activity) })
        dock.click(activity)
        await wait { tools.stats?.isOpen == true }
        #expect(tools.stats?.isOpen == true)
        // Its widget is taken out.
        dock.remove(at: try #require(activity.place))
        #expect(card() == nil)
        await wait { tools.stats?.isOpen == false }
        #expect(tools.stats?.isOpen == false)
        dock.cancelCountdown()
        dock.stop()
    }

    /// The windows above an icon, with the real panel.
    @Test func previewsOpenAndClose() async throws {
        store.edit { $0.settings.dock.hiding = .never }
        windows.all = [window(1, "One"), window(2, "Two")]
        let screen = try #require(NSScreen.screens.first)
        let away = NSPoint(x: screen.frame.midX, y: screen.frame.maxY - 100)
        var mouse = away
        let dock = Dock(
            settings: store, tools: nil, apple: apple, power: FakePower(), windows: windows,
            programs: { Self.running }, mouse: { mouse }, removed: mac.removedByHand, home: mac.home,
            note: note, meetings: { [meetings] in meetings },
            readsTrash: { false }, ring: {})
        dock.settingsChanged()
        func panel() -> NSWindow? {
            NSApplication.shared.windows.first { $0 is DockPanel && $0.isVisible && $0.level == .popUpMenu }
        }
        let notes = try #require(dock.tiles.firstIndex { $0.bundleID == "com.apple.Notes" })
        let x = dock.first.layout.slots[notes].middle
        mouse = NSPoint(x: screen.frame.midX + x, y: screen.visibleFrame.minY + 25)
        dock.first.point(at: x)
        // Only after a moment.
        #expect(panel() == nil)
        await wait { panel() != nil && dock.windowPictures.count == 2 }
        let shown = try #require(panel())
        #expect(shown.frame.width > 2 * DockPreviews.card.width && dock.windowPictures.count == 2)
        // The pointer may go up to the windows, also after the regular looks at it.
        mouse = NSPoint(x: shown.frame.midX, y: shown.frame.midY)
        try await Task.sleep(for: .milliseconds(600))
        #expect(panel() != nil && dock.first.isWanted)
        mouse = away
        await wait { panel() == nil }
        #expect(panel() == nil && !dock.first.isWanted)
        dock.stop()
    }

    // MARK: Sides and screens

    @Test func eachScreenHasItsOwnDock() throws {
        let second = DockScreen(
            id: 2, frame: CGRect(x: 1710, y: 200, width: 420, height: 700),
            free: CGRect(x: 1710, y: 200, width: 420, height: 680))
        var screens = [Self.screen, second]
        let dock = make(screens: { screens })
        #expect(dock.places.map(\.screen.id) == [1])
        store.edit { $0.settings.dock.screens = .all }
        dock.settingsChanged()
        #expect(dock.places.map(\.screen.id) == [1, 2])
        let (one, two) = (dock.places[0], dock.places[1])
        // Smaller where there is less room, and the pointer is only on one.
        store.edit { $0.settings.dock.size = 88 }
        #expect(two.layout.icon < one.layout.icon && two.layout.width <= 420)
        two.point(at: 0)
        #expect(two.isWanted && !one.isWanted && one.pointer == nil)
        // Something moved on one is moved on both.
        let notes = try #require(dock.tiles.firstIndex { $0.bundleID == "com.apple.Notes" })
        two.drag("com.apple.Notes", by: two.layout.slots[0].start - two.layout.slots[notes].middle)
        two.drop(isFar: false)
        #expect(dock.items.first?.bundleID == "com.apple.Notes" && one.dragged == nil)
        // The first screen is unplugged and comes back. The Dock that stays is the same one.
        screens = [second]
        dock.refresh()
        #expect(dock.places.count == 1 && dock.places[0] === two && dock.main === two)
        screens = [Self.screen, second]
        dock.refresh()
        #expect(dock.places.count == 2 && dock.places[1] === two && dock.places[0] !== one)
        screens = []
        dock.refresh()
        #expect(dock.places.isEmpty && dock.main == nil)
        dock.stop()
    }

    @Test func theRoomOfTheMacsDockIsUsedWhenItIsHidden() {
        let frame = Self.screen.frame
        func screen(x: CGFloat = 0, dock: CGFloat) -> DockScreen {
            DockScreen(
                id: 1, frame: frame,
                free: CGRect(x: x, y: dock, width: frame.width - x, height: 1070 - dock))
        }
        // At the start the Mac's Dock is still there, below or at the left.
        var now = screen(dock: 90)
        store.edit { $0.settings.dock.hidesAppleDock = true }
        let dock = make(screens: { [now] })
        #expect(dock.first.geometry.area == CGRect(x: 0, y: 0, width: frame.width, height: 1070))
        now = screen(x: 90, dock: 0)
        dock.checkPlace()
        #expect(dock.first.geometry.area == CGRect(x: 0, y: 0, width: frame.width, height: 1070))
        // Not hidden: ours stays above it, and comes down by itself when it goes.
        now = screen(dock: 90)
        store.edit { $0.settings.dock.hidesAppleDock = false }
        dock.settingsChanged()
        #expect(dock.first.geometry.area.minY == 90)
        now = screen(dock: 0)
        dock.checkPlace()
        #expect(dock.first.geometry.area.minY == 0)
        dock.stop()
    }

    @Test func turningTheDockKeepsWhatIsInIt() {
        let dock = make()
        let tiles = dock.tiles
        for side in DockSide.allCases {
            store.edit { $0.settings.dock.side = side }
            dock.settingsChanged()
            #expect(dock.first.geometry.side == side && dock.tiles == tiles)
            #expect(dock.first.layout.width <= dock.first.geometry.length)
        }
        dock.stop()
    }

    /// Two halves of the real screen stand for two screens, with real windows.
    @Test(arguments: DockSide.allCases)
    func windowsLieAtTheirEdge(_ side: DockSide) async throws {
        store.edit {
            $0.settings.dock.hiding = .never
            $0.settings.dock.side = side
            $0.settings.dock.screens = .all
            $0.settings.dock.items = [.finder, DockItem(.trash), DockItem(.widget, widget: .timer)]
        }
        let real = try #require(NSScreen.screens.first).visibleFrame
        let halves = [real.minX, real.midX].enumerated().map { index, x in
            let area = CGRect(x: x, y: real.minY, width: real.width / 2, height: real.height)
            return DockScreen(id: CGDirectDisplayID(index + 1), frame: area, free: area)
        }
        var mouse = NSPoint(x: real.midX, y: real.midY)
        windows.all = [window(1, "One"), window(2, "Two")]
        let dock = Dock(
            settings: store, tools: nil, apple: apple, power: FakePower(), windows: windows,
            programs: { [Self.running[0]] }, mouse: { mouse }, screens: { halves },
            removed: mac.removedByHand, home: mac.home, note: note, meetings: { [meetings] in meetings },
            readsTrash: { false }, ring: {})
        dock.settingsChanged()
        func panels(_ level: NSWindow.Level) -> [CGRect] {
            NSApplication.shared.windows.filter { $0 is DockPanel && $0.isVisible && $0.level == level }
                .map(\.frame).sorted { $0.minX < $1.minX }
        }
        let docks = panels(NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow))))
        #expect(docks.count == 2)
        for (frame, half) in zip(docks, halves) {
            #expect(half.free.insetBy(dx: -1, dy: -1).contains(frame))
            switch side {
            case .bottom: #expect(frame.minY == half.free.minY && frame.width > frame.height)
            case .left: #expect(frame.minX == half.free.minX && frame.height > frame.width)
            case .right: #expect(frame.maxX == half.free.maxX && frame.height > frame.width)
            }
        }
        // A card and the windows of an app open beside their icon on the second screen.
        let place = dock.places[1]
        func check(_ id: String, _ frame: CGRect) throws {
            let index = try #require(dock.tiles.firstIndex { $0.id == id })
            let glass = DockView.below + DockView.barHeight(place.layout(pointer: nil).icon)
            #expect(halves[1].free.contains(frame))
            let near = NSPoint(x: side == .right ? frame.maxX : frame.minX, y: frame.minY)
            #expect(abs(place.geometry.away(near) - glass) <= DockView.rise + 0.5)
            let icon = place.geometry.rect(
                along: place.layout.slots[index].middle, length: 0, away: glass, depth: 0)
            #expect(frame.insetBy(dx: -30, dy: -30).contains(icon.origin))
        }
        let timer = try #require(dock.tiles.first { $0.kind == .widget(.timer) })
        dock.click(timer, from: .dock(place))
        try check(timer.id, try #require(panels(.popUpMenu).first))
        #expect(place.isHeld && !dock.places[0].isHeld)
        dock.click(timer, from: .dock(place))
        #expect(panels(.popUpMenu).isEmpty)
        let notes = try #require(dock.tiles.firstIndex { $0.bundleID == "com.apple.Notes" })
        let x = place.layout.slots[notes].middle
        mouse = place.geometry.rect(along: x, length: 0, away: 25, depth: 0).origin
        place.point(at: x)
        await wait { !panels(.popUpMenu).isEmpty }
        try check("com.apple.Notes", try #require(panels(.popUpMenu).first))
        dock.stop()
        #expect(panels(.popUpMenu).isEmpty)
    }

    // MARK: Off means off

    private struct WeakTool { weak var tool: Dock? }

    @Test func onAndOffAHundredTimesLeavesNothing() async {
        await CountingTurn.take()
        defer { CountingTurn.give() }
        let host = ToolHost(settings: store) { [self] _, settings in
            // With its real windows, far below a second each.
            Dock(
                settings: settings, tools: nil, apple: apple, power: FakePower(), windows: windows,
                programs: { [] },
                removed: mac.removedByHand, home: mac.home, note: note, meetings: { [meetings] in meetings },
                readsTrash: { false }, ring: {})
        }
        func wait(until done: () -> Bool) async {
            for _ in 0..<1000 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
        }
        store.edit {
            $0.settings.dock.hidesAppleDock = true
            $0.settings.dock.items = [
                .finder, DockItem(.trash), DockItem(.widget, widget: .clock, spot: .both),
            ]
        }
        host.start()
        let before = NSApplication.shared.windows.count
        var held: [WeakTool] = []
        for _ in 0..<100 {
            store.edit { $0.settings.dock.isOn = true }
            await wait { host.dock != nil }
            held.append(WeakTool(tool: host.dock))
            store.edit { $0.settings.dock.isOn = false }
            await wait { host.dock == nil }
        }
        await wait { held.allSatisfy { $0.tool == nil } }
        #expect(held.count == 100)
        #expect(held.indices.filter { held[$0].tool != nil } == [])
        #expect(!apple.isHidden)
        await wait { NSApplication.shared.windows.count < before + 20 }
        let kinds = Dictionary(grouping: NSApplication.shared.windows) {
            "\(type(of: $0)) visible \($0.isVisible)"
        }.mapValues(\.count)
        #expect(NSApplication.shared.windows.count < before + 20, "\(kinds)")
        host.stop()
    }

    private var pictureFolder: URL {
        get throws { URL(filePath: try #require(ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"])) }
    }

    /// Light and dark. Without a size the view takes its own.
    private func draw(_ name: String, _ view: some View, _ size: NSSize? = nil) async throws {
        for isDark in [false, true] {
            let host = NSHostingView(
                rootView: view.background(Theme.Palette.desktop).environment(\.hasSolidGlass, true)
                    .environment(
                        \.colorScheme, isDark ? .dark : .light))
            host.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            host.frame = NSRect(origin: .zero, size: size ?? host.fittingSize)
            let window = NSWindow(
                contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(500))
            let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: picture)
            let data = try #require(picture.representation(using: .png, properties: [:]))
            try data.write(to: pictureFolder.appending(path: "dock-\(name)\(isDark ? "-dark" : "").png"))
            window.close()
        }
    }

    /// The Dock with apps every Mac has, over a colour.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"] != nil))
    func dockSnapshots() async throws {
        let apps = ["Calendar", "Notes", "Reminders", "Maps", "Photos", "Music"].map { name in
            let path = "/System/Applications/\(name).app"
            return DockItem(.app, path: path, bundleID: Bundle(path: path)?.bundleIdentifier)
        }
        let many = mac.home + "/Many"
        for index in 1...14 { try mac.write(many + "/Letter number \(index).txt") }
        func widget(_ kind: DockWidget) -> DockItem { DockItem(.widget, widget: kind) }
        store.edit {
            $0.settings.awake.isOn = true
            $0.settings.mic.isOn = true
            $0.settings.stats.isOn = true
            $0.settings.dock.items =
                [widget(.clock), widget(.battery), DockItem(.split), .finder] + apps + [
                    DockItem(.split), DockItem(.folder, path: many, folder: DockFolder(isStack: true)),
                    DockItem(.trash), DockItem(.split), widget(.activity), widget(.timer), widget(.awake),
                    widget(.microphone), DockItem(.split),
                ]
        }
        windows.all = [
            window(1, "Shopping list"), window(2, "A very long title of a note about the next journey"),
            window(3, "Old ideas", isMinimized: true),
            window(4, "", isMinimized: true, app: "/System/Applications/Calendar.app"),
        ]
        let tools = ToolHost.standIns(settings: store)
        tools.start()
        defer { tools.stop() }
        for _ in 0..<5 { tools.stats?.look() }
        tools.awake?.turnOn(for: .untilOff)
        for (name, hover) in [("rest", DockHover.rise), ("rise", .rise), ("grow", .grow), ("drag", .none)] {
            store.edit { $0.settings.dock.hover = hover }
            let dock = Dock(
                settings: store, tools: tools, apple: apple, power: FakePower(),
                windows: windows,
                programs: { Self.running },
                showsWindow: false, removed: mac.removedByHand, home: mac.home, note: note,
                meetings: { [meetings] in meetings },
                readsTrash: { true }, ring: {}
            )
            dock.settingsChanged()
            let shownWindows = await dock.windows(
                of: try #require(dock.tiles.first { $0.path == Self.notes }))
            await dock.takePictures(of: shownWindows, app: Self.notes)
            for _ in 0..<200 where dock.stacks.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
            if ["rise", "grow"].contains(name) { dock.first.point(at: dock.first.layout.slots[6].middle) }
            if name == "drag" { dock.first.drag("widget clock", by: 330) }
            try await draw(name, DockView(dock: dock, place: dock.first), NSSize(width: 1400, height: 130))
            if name != "drag" {
                store.edit { $0.settings.dock.side = name == "grow" ? .right : .left }
                dock.settingsChanged()
                try await draw(
                    "side-\(name)", DockView(dock: dock, place: dock.first), NSSize(width: 130, height: 1070))
                store.edit { $0.settings.dock.side = .bottom }
                dock.settingsChanged()
            }
            if name == "rest" {
                let items = dock.items
                await meetings.ask()
                dock.note.text = "Call Anna about the garden\nMilk"
                store.edit {
                    $0.settings.clipboard.isOn = true
                    $0.settings.dock.items =
                        [.finder, DockItem(.trash), DockItem(.split)]
                        + [.meeting, .notes, .copies, .network, .storage].map(widget)
                }
                dock.settingsChanged()
                try await draw(
                    "more", DockView(dock: dock, place: dock.first), NSSize(width: 900, height: 130))
                store.edit { $0.settings.dock.side = .left }
                dock.settingsChanged()
                try await draw(
                    "more-side", DockView(dock: dock, place: dock.first), NSSize(width: 130, height: 900))
                store.edit { $0.settings.dock.side = .bottom }
                for widget in [DockWidget.meeting, .notes] {
                    try await draw("card-\(widget.rawValue)", DockCard(dock: dock, widget: widget))
                }
                try await draw(
                    "card-copies",
                    CopiesCard(dock: dock, copies: FakeCopies.all).frame(width: Theme.Size.dockCard)
                        .modifier(DockCardGlass()))
                store.edit { $0.settings.dock.items = items }
                dock.settingsChanged()
                let folder = try #require(dock.tiles.firstIndex { $0.kind == .folder })
                let slot = dock.first.layout.slots[folder]
                for (kind, x) in [("into", slot.middle), ("beside", slot.start)] {
                    let files = DockDrop(
                        target: kind == "into" ? .tile(dock.tiles[folder].id) : .gap, operation: .copy,
                        title: "", act: {})
                    dock.first.show(files, at: x)
                    try await draw(
                        "drop-\(kind)", DockView(dock: dock, place: dock.first),
                        NSSize(width: 1400, height: 130))
                }
                dock.first.show(nil, at: 0)
                try await draw(
                    "previews",
                    DockPreviews(
                        dock: dock, windows: shownWindows, room: 1200, choose: { _ in }, end: { _ in }))
                try await draw(
                    "previews-side",
                    DockPreviews(
                        dock: dock, windows: shownWindows, room: 1000, isUpright: true, choose: { _ in },
                        end: { _ in }))
                for widget in [DockWidget.clock, .battery, .activity, .timer, .awake, .microphone] {
                    if widget == .timer { dock.startCountdown(minutes: 25) }
                    try await draw("card-\(widget.rawValue)", DockCard(dock: dock, widget: widget))
                }
                for (view, most) in [(DockFolder.View.grid, 60), (.fan, 9)] {
                    let content = try #require(DockFiles.list(many, order: .name, most: most))
                    try await draw(
                        "folder-\(view.rawValue)",
                        DockFolderCard(
                            title: "Many", content: content, view: view, openFinder: { _ in }, close: {})
                    )
                }
            }
            dock.stop()
        }
    }
}
