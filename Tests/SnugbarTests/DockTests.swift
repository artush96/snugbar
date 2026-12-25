import AppKit
import SnugbarCore
import SwiftUI
import Testing

@testable import Snugbar

@MainActor
@Suite(.serialized)
struct DockTests {
    /// Settings of an invented Dock.
    private final class Values: @unchecked Sendable {
        var all: [String: Any] = [:]
        var restarts = 0
    }
    private let mac = TemporaryMac()
    private let store: ConfigStore
    private let values = Values()
    private let apple = FakeAppleDock()

    init() { store = ConfigStore(file: mac.data.appending(path: "config.json")) }

    private var control: AppleDockSwitch {
        AppleDockSwitch(
            file: mac.data.appending(path: "Dock/before.json"), read: { [values] in values.all[$0] },
            write: { [values] in values.all[$0] = $1 }, restart: { [values] in values.restarts += 1 })
    }

    private func make(
        programs: [DockTile.Program] = [], now: @escaping () -> Date = { .now },
        ring: @escaping () -> Void = {}
    ) -> Dock {
        let dock = Dock(
            settings: store, tools: nil, apple: apple, power: FakePower(), programs: { programs }, now: now,
            showsWindow: false, removed: mac.removedByHand, readsTrash: { false }, ring: ring)
        dock.settingsChanged()
        return dock
    }

    // MARK: Apple's Dock

    @Test func theDockComesBackAsItWas() {
        for before in [[:], ["autohide": true], ["autohide": false, "autohide-delay": 0.15]]
            as [[String: Any]]
        {
            values.all = before
            #expect(control.hide() && control.isHidden)
            #expect(
                values.all["autohide"] as? Bool == true && values.all["autohide-delay"] as? Double == 1000)
            // Twice, as after a crash: our own values are not taken for the user's.
            #expect(control.hide())
            control.giveBack()
            #expect(values.all as NSDictionary == before as NSDictionary)
            #expect(!control.isHidden)
            let restarts = values.restarts
            control.giveBack()
            #expect(values.restarts == restarts)
        }
        // The file is gone but our values are still there.
        values.all = ["autohide": true, "autohide-delay": 1000.0]
        #expect(control.hide())
        control.giveBack()
        #expect(values.all.isEmpty)
    }

    @Test func withoutAWayBackNothingIsHidden() throws {
        try mac.write(mac.data.path(percentEncoded: false) + "/Dock")
        #expect(!control.hide())
        #expect(values.all.isEmpty && values.restarts == 0)
    }

    @Test func theGuardGivesBackAfterACrash() {
        values.all = ["autohide-delay": 0.15]
        #expect(control.hide())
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

    @Test func hidingFollowsTheSwitch() {
        store.edit { $0.settings.dock.hidesAppleDock = true }
        let dock = make()
        #expect(apple.isHidden)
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
            dock.drag(id, by: x - dock.layout.slots[index].middle)
            #expect(dock.mark != nil)
            dock.drop(isFar: isFar)
            #expect(dock.dragged == nil && dock.mark == nil)
        }
        // The clock to the front, an app to the widgets.
        try drag("widget clock", to: dock.layout.bars[0].slot.start)
        #expect(dock.items.first?.widget == .clock)
        try drag("com.apple.Notes", to: dock.layout.bars[1].slot.end)
        #expect(dock.tiles.last?.bundleID == "com.apple.Notes")
        // The running app stays beside Finder.
        #expect(dock.layout.bars[0].tiles.contains(try #require(dock.tiles.firstIndex { $0.id == "extra" })))
        // A third and a fourth piece.
        dock.add(DockItem(.split))
        dock.add(DockItem(.split), before: 1)
        #expect(dock.layout.bars.count == 4 && dock.layout.bars[3].tiles.isEmpty)
        try drag("trash", to: dock.layout.bars[3].slot.middle)
        #expect(dock.items.last?.kind == .trash)
        #expect(place("extra", dock) == nil)
        try drag("extra", to: dock.layout.bars[0].slot.start)
        #expect(place("extra", dock) == 0)
        try drag("extra", to: 0, isFar: true)
        #expect(place("extra", dock) == nil)
        // Finder can't be thrown out.
        try drag(DockTile.finder, to: 0, isFar: true)
        #expect(place(DockTile.finder, dock) != nil)
        dock.readAppleDock()
        #expect(dock.layout.bars.count == 2 && dock.items.count { $0.kind == .widget } == 5)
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
        let end = dock.layout.bars[1].slot.end
        let keepsApp = try #require(dock.takes([url("Tool.app")], on: finder, at: dock.layout.slots[0].start))
        keepsApp()
        #expect(dock.items.first?.path.hasSuffix("/Tool.app") == true)
        let keepsFolder = try #require(dock.takes([url("Folder")], on: nil, at: end))
        keepsFolder()
        #expect(dock.tiles.last?.kind == .folder)
        #expect(dock.items.last { $0.kind == .folder }?.folder == DockFolder())
        #expect(dock.takes([url("letter.txt")], on: nil, at: 0) == nil)
        #expect(dock.takes([url("letter.txt")], on: finder, at: 0) == nil)
        #expect(dock.takes([url("letter.txt")], on: calendar, at: 0) != nil)
        #expect(dock.takes([], on: calendar, at: 0) == nil)
        dock.stop()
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

    @Test func aFullTrashIsSeenWithoutReadingIt() throws {
        #expect(!FinderTrash.isFull(mac.trashFolder) && !FinderTrash.isFull(mac.base + "/none"))
        try mac.write(mac.trashFolder + "/.DS_Store")
        #expect(!FinderTrash.isFull(mac.trashFolder))
        try mac.write(mac.trashFolder + "/a")
        #expect(FinderTrash.isFull(mac.trashFolder))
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
        dock.point(at: 0)
        #expect(dock.isWanted && dock.hovered != nil)
        dock.point(at: nil)
        #expect(!dock.isWanted && dock.hovered == nil)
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
            settings: store, tools: tools, apple: apple, power: FakePower(), programs: { [] },
            removed: mac.removedByHand, readsTrash: { false }, ring: {})
        dock.settingsChanged()
        func card() -> DockPanel? {
            NSApplication.shared.windows.lazy.compactMap { $0 as? DockPanel }.first {
                $0.canBecomeKey && $0.isVisible
            }
        }
        func wait(until done: () -> Bool) async {
            for _ in 0..<400 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
        }
        let timer = try #require(dock.tiles.first { $0.kind == .widget(.timer) })
        dock.click(timer)
        let first = try #require(card())
        let (height, floor) = (first.frame.height, first.frame.minY)
        #expect(height > 100 && dock.isHeld)
        // Pause and stop appear.
        dock.startCountdown(minutes: 5)
        await wait { first.frame.height > height }
        #expect(first.frame.height > height, "\(first.frame.height) \(height)")
        #expect(first.frame.minY == floor, "\(first.frame.minY) \(floor)")
        first.cancelOperation(nil)
        #expect(card() == nil && !dock.isHeld)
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

    // MARK: Off means off

    private struct WeakTool { weak var tool: Dock? }

    @Test func onAndOffAHundredTimesLeavesNothing() async {
        await CountingTurn.take()
        defer { CountingTurn.give() }
        let host = ToolHost(settings: store) { [self] _, settings in
            // With its real windows, far below a second each.
            Dock(
                settings: settings, tools: nil, apple: apple, power: FakePower(), programs: { [] },
                removed: mac.removedByHand, readsTrash: { false }, ring: {})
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
        let windows = NSApplication.shared.windows.count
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
        await wait { NSApplication.shared.windows.count < windows + 20 }
        let kinds = Dictionary(grouping: NSApplication.shared.windows) {
            "\(type(of: $0)) visible \($0.isVisible)"
        }.mapValues(\.count)
        #expect(NSApplication.shared.windows.count < windows + 20, "\(kinds)")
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
        let tools = ToolHost.standIns(settings: store)
        tools.start()
        defer { tools.stop() }
        for _ in 0..<5 { tools.stats?.look() }
        tools.awake?.turnOn(for: .untilOff)
        for (name, hover) in [("rest", DockHover.rise), ("rise", .rise), ("grow", .grow), ("drag", .none)] {
            store.edit { $0.settings.dock.hover = hover }
            let dock = Dock(
                settings: store, tools: tools, apple: apple, power: FakePower(),
                programs: {
                    [DockTile.Program(bundleID: "com.apple.iCal", path: "/System/Applications/Calendar.app")]
                },
                showsWindow: false, removed: mac.removedByHand, readsTrash: { true }, ring: {})
            dock.settingsChanged()
            for _ in 0..<200 where dock.stacks.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
            if ["rise", "grow"].contains(name) { dock.point(at: dock.layout.slots[6].middle) }
            if name == "drag" { dock.drag("widget clock", by: 330) }
            try await draw(name, DockView(dock: dock), NSSize(width: 1400, height: 130))
            if name == "rest" {
                for widget in DockWidget.allCases where widget != .mirror {
                    if widget == .timer { dock.startCountdown(minutes: 25) }
                    try await draw("card-\(widget.rawValue)", DockCard(dock: dock, widget: widget))
                }
                for (view, most) in [(DockFolder.View.grid, 60), (.fan, 9)] {
                    let content = try #require(DockFiles.list(many, order: .name, most: most))
                    try await draw(
                        "folder-\(view.rawValue)",
                        DockFolderCard(title: "Many", content: content, view: view, openFinder: {}, close: {})
                    )
                }
            }
            dock.stop()
        }
    }
}
