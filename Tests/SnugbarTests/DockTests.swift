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
            showsWindow: false, ring: ring)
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

    @Test func startsWithTheAppsOfTheMac() {
        let dock = make()
        #expect(store.settings.dock.items == apple.kept)
        let calendar = apple.kept[0]
        dock.remove(at: 0)
        #expect(!dock.tiles.contains { $0.bundleID == "com.apple.iCal" })
        apple.kept = []
        // Read only once.
        dock.settingsChanged()
        #expect(dock.items.count == 2)
        dock.keep(calendar)
        dock.keep(calendar)
        #expect(dock.items.count == 3)
        dock.stop()
    }

    @Test func draggingMovesAndTakesOut() throws {
        let dock = make()
        let notes = try #require(dock.tiles.firstIndex { $0.bundleID == "com.apple.Notes" })
        let step = dock.layout.slots[notes].middle - dock.layout.slots[notes - 1].middle
        dock.drag("com.apple.Notes", by: -step)
        dock.drop(isFar: false)
        #expect(dock.items.map(\.bundleID) == ["com.apple.Notes", "com.apple.iCal", nil])
        // An app doesn't go between the folders.
        dock.drag("com.apple.Notes", by: 5000)
        dock.drop(isFar: false)
        #expect(dock.items.first?.bundleID == "com.apple.Notes")
        dock.drag("com.apple.Notes", by: 0)
        dock.drop(isFar: true)
        #expect(dock.items.count == 2 && dock.dragged == nil)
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
        let trash = try #require(dock.tiles.first { $0.kind == .trash })
        let keepsApp = try #require(dock.takes([url("Tool.app")], on: finder))
        keepsApp()
        let keepsFolder = try #require(dock.takes([url("Folder")], on: trash))
        keepsFolder()
        #expect(dock.items.suffix(2).map(\.kind) == [.app, .folder])
        #expect(dock.takes([url("letter.txt")], on: trash) == nil)
        #expect(dock.takes([url("letter.txt")], on: finder) == nil)
        #expect(dock.takes([url("letter.txt")], on: calendar) != nil)
        #expect(dock.takes([], on: calendar) == nil)
        dock.stop()
    }

    @Test func widgetsWaitForTheirTool() {
        store.edit { $0.settings.dock.widgets = [.clock, .awake] }
        let dock = make()
        #expect(dock.widgets == [.clock])
        store.edit { $0.settings.awake.isOn = true }
        dock.settingsChanged()
        #expect(dock.tiles.last?.kind == .widget(.awake))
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

    @Test func newestFilesOfAFolder() throws {
        #expect(DockWindow.newest(in: mac.home + "/none") == nil)
        for index in 0..<30 { try mac.write(mac.home + "/many/\(index)") }
        try mac.write(mac.home + "/many/.hidden")
        let files = try #require(DockWindow.newest(in: mac.home + "/many"))
        #expect(files.count == 25 && !files.contains { $0.lastPathComponent == ".hidden" })
    }

    // MARK: Off means off

    private struct WeakTool { weak var tool: Dock? }

    @Test func onAndOffAHundredTimesLeavesNothing() async {
        await CountingTurn.take()
        defer { CountingTurn.give() }
        let host = ToolHost(settings: store) { [self] _, settings in
            // With its real windows, far below a second each.
            Dock(settings: settings, tools: nil, apple: apple, power: FakePower(), programs: { [] }, ring: {})
        }
        func wait(until done: () -> Bool) async {
            for _ in 0..<1000 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
        }
        store.edit { $0.settings.dock.hidesAppleDock = true }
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
        #expect(held.count == 100 && !held.contains { $0.tool != nil })
        #expect(!apple.isHidden)
        await wait { NSApplication.shared.windows.count < windows + 20 }
        #expect(NSApplication.shared.windows.count < windows + 20)
        host.stop()
    }

    /// The Dock with apps every Mac has, over a colour.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"] != nil))
    func dockSnapshots() async throws {
        let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"]))
        let names = ["Calendar", "Notes", "Reminders", "Maps", "Photos", "Music", "Mail", "Messages"]
        apple.kept =
            names.map { name in
                let path = "/System/Applications/\(name).app"
                return DockItem(.app, path: path, bundleID: Bundle(path: path)?.bundleIdentifier)
            } + [DockItem(.space), DockItem(.folder, path: "/Users/Shared")]
        store.edit {
            $0.settings.awake.isOn = true
            $0.settings.mic.isOn = true
            $0.settings.stats.isOn = true
            $0.settings.dock.widgets = [.clock, .battery, .activity, .timer, .awake, .microphone]
        }
        let tools = ToolHost.standIns(settings: store)
        tools.start()
        defer { tools.stop() }
        for _ in 0..<5 { tools.stats?.look() }
        tools.awake?.turnOn(for: .untilOff)
        for (name, hover) in [("rest", DockHover.rise), ("rise", .rise), ("grow", .grow)] {
            store.edit { $0.settings.dock.hover = hover }
            let dock = Dock(
                settings: store, tools: tools, apple: apple, power: FakePower(),
                programs: {
                    [DockTile.Program(bundleID: "com.apple.iCal", path: "/System/Applications/Calendar.app")]
                },
                showsWindow: false, ring: {})
            dock.settingsChanged()
            if name != "rest" { dock.point(at: dock.layout.slots[4].middle) }
            for isDark in [false, true] {
                let view = DockView(dock: dock).frame(width: 1240, height: 130)
                    .background(Theme.Palette.desktop)
                    .environment(\.colorScheme, isDark ? .dark : .light)
                let host = NSHostingView(rootView: view)
                host.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
                host.frame = NSRect(x: 0, y: 0, width: 1240, height: 130)
                let window = NSWindow(
                    contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(400))
                let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: picture)
                try #require(picture.representation(using: .png, properties: [:]))
                    .write(to: folder.appending(path: "dock-\(name)\(isDark ? "-dark" : "").png"))
                window.close()
            }
            dock.stop()
        }
    }
}
