import AppKit
import SnugbarCore
import SwiftUI
import Testing

@testable import Snugbar

@MainActor
@Suite(.serialized)
struct TorrentToolTests {
    private let mac = TemporaryMac()
    private let store: ConfigStore
    private let engine = FakeTorrents()
    private let link = "magnet:?xt=urn:btih:c12fe1c06bba254a9dc9f519b335aa7c1367a88a&dn=Film"

    private final class Sleep: SleepBlocking {
        var isHeld = false
        func hold(keepsScreenOn: Bool, until end: Date?) -> Bool {
            isHeld = !keepsScreenOn
            return true
        }
        func release() { isHeld = false }
    }

    init() {
        store = ConfigStore(file: mac.data.appending(path: "config.json"))
        store.edit { $0.settings.torrents.isOn = true }
    }

    private func make(
        _ sleep: any SleepBlocking = FakeSleep(), now: @escaping () -> Date = { .now },
        tell: @escaping (String) -> Void = { _ in }
    ) -> Torrents {
        Torrents(
            settings: store, folder: mac.data.appending(path: "Torrents"), engine: engine, sleep: sleep,
            home: mac.home, trash: mac.trash, now: now, tell: tell)
    }

    private func state(_ status: TorrentStatus, done: Int = 500, size: Int = 1000) throws -> TorrentState {
        let source = try #require(TorrentSource(magnet: link))
        var state = TorrentState(hash: source.hash)
        state.name = "Film"
        state.status = status
        state.done = done
        state.size = size
        state.folder = mac.home + "/Downloads"
        state.root = "Film"
        return state
    }

    private func report(_ states: TorrentState...) {
        var report = TorrentReport()
        report.torrents = states
        engine.onReport?(report)
    }

    @Test func nothingRunsUntilSomethingIsAdded() throws {
        let tool = make()
        tool.settingsChanged()
        #expect(!engine.isRunning)
        #expect(!tool.open(text: "hello") && tool.hasUnreadable)
        #expect(tool.open(text: link) && !tool.hasUnreadable && tool.offered.count == 1)
        #expect(tool.open(text: link) && tool.offered.count == 1)
        #expect(!engine.isRunning)
        let source = tool.offered[0]
        tool.add(source, to: "/x", skipped: [], isInOrder: true)
        #expect(engine.isRunning && tool.offered.isEmpty)
        guard case .settings(let settings) = engine.sent.first else { return #expect(Bool(false)) }
        #expect(settings == store.settings.torrents.engine(now: .now))
        guard case .add(let added, let folder, let priorities, true, false) = engine.sent.last else {
            return #expect(Bool(false))
        }
        #expect(added == source && folder == "/x" && priorities == nil)
        tool.stop()
        #expect(!engine.isRunning)
    }

    @Test func itKeepsAwakeAndTellsOnlyWhileLoading() throws {
        let sleep = Sleep()
        var told: [String] = []
        var time = Date.now
        let tool = make(sleep, now: { time }, tell: { told.append($0) })
        #expect(tool.open(text: link))
        tool.add(tool.offered[0], to: "/x", skipped: [], isInOrder: false)
        report(try state(.loading))
        #expect(sleep.isHeld && told.isEmpty)
        report(try state(.sharing, done: 1000))
        report(try state(.done, done: 1000))
        #expect(!sleep.isHeld && told == [Strings.torrentFinished("Film")])
        // Nothing to do any more: the process ends after a while.
        tool.tick()
        #expect(engine.isRunning)
        time += 61
        tool.tick()
        #expect(!engine.isRunning && tool.torrents.count == 1)
        report(try state(.loading))
        #expect(sleep.isHeld)
        tool.stop()
        #expect(!sleep.isHeld)
    }

    @Test func itStartsAgainAfterACrashButNotForever() throws {
        let tool = make()
        #expect(tool.open(text: link))
        tool.add(tool.offered[0], to: "/x", skipped: [], isInOrder: false)
        for _ in 0..<2 {
            engine.isRunning = false
            engine.onCrash?()
            #expect(engine.isRunning && !tool.hasCrashed)
        }
        engine.isRunning = false
        engine.onCrash?()
        #expect(!engine.isRunning && tool.hasCrashed)
        tool.tryAgain()
        #expect(engine.isRunning && !tool.hasCrashed)
        tool.stop()
    }

    @Test func onlyTheAskedFilesGoToTheTrash() async throws {
        let film = mac.home + "/Downloads/Film"
        let other = mac.home + "/Downloads/Other"
        try mac.write(film + "/a", Data([1]))
        try mac.write(other + "/a", Data([1]))
        let tool = make()
        report(try state(.done))
        await tool.remove(try state(.done), withFiles: false)
        #expect(FileManager.default.fileExists(atPath: film))
        await tool.remove(try state(.done), withFiles: true)
        #expect(!FileManager.default.fileExists(atPath: film))
        #expect(FileManager.default.fileExists(atPath: other) && tool.notTrashed == nil)
        // A damaged list must not reach outside.
        var wrong = try state(.done)
        wrong.root = "../Downloads"
        await tool.remove(wrong, withFiles: true)
        wrong.root = ""
        await tool.remove(wrong, withFiles: true)
        #expect(FileManager.default.fileExists(atPath: other))
        tool.stop()
    }

    private struct Weak { weak var tool: (any Tool)? }

    @Test func onAndOffAHundredTimesLeavesNothing() async throws {
        store.edit { $0.settings.torrents.isOn = false }
        let host = ToolHost(settings: store, make: { [self] _, _ in make() })
        host.start()
        var held: [Weak] = []
        func wait(until isDone: () -> Bool) async {
            for _ in 0..<500 where !isDone() { try? await Task.sleep(for: .milliseconds(5)) }
        }
        for _ in 0..<100 {
            store.edit { $0.settings.torrents.isOn = true }
            await wait { host.tools.count == 1 }
            host.torrents?.send(.look(nil))
            held += host.tools.values.map { Weak(tool: $0) }
            store.edit { $0.settings.torrents.isOn = false }
            await wait { host.tools.isEmpty }
            #expect(!engine.isRunning)
        }
        // `forget` waits three seconds for the process.
        await wait { held.allSatisfy { $0.tool == nil } }
        #expect(held.count == 100 && held.allSatisfy { $0.tool == nil })
        host.stop()
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"] != nil))
    func torrentSnapshots() throws {
        let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"]))
        let tool = make()
        func window(_ name: String) throws {
            for isDark in [false, true] {
                try AppTests.saveWindow(
                    ToolFrame(
                        id: .torrents, openSettings: {},
                        content: AnyView(TorrentsWindow(store: store, tool: tool))),
                    to: folder.appending(path: "torrents-\(name)\(isDark ? "-dark" : "").png"), isDark: isDark
                )
            }
        }
        try window("empty")
        #expect(tool.open(text: link))
        try window("offer")
        tool.dropOffer()
        func one(_ number: UInt8, _ name: String, _ status: TorrentStatus, _ done: Int) throws -> TorrentState
        {
            var one = TorrentState(hash: try #require(InfoHash(Array(repeating: number, count: 20))))
            one.name = name
            one.status = status
            one.size = 1_400_000_000
            one.done = done
            one.root = name
            return one
        }
        var first = try one(1, "Big Buck Bunny", .loading, 600_000_000)
        first.down = 5_200_000
        first.peers = 23
        first.files = [
            .init(path: "Big Buck Bunny/film.mp4", size: 1_300_000_000, done: 550_000_000, priority: .high),
            .init(path: "Big Buck Bunny/poster.jpg", size: 100_000_000, done: 50_000_000, priority: .normal),
        ]
        first.trackers = [.init(host: "tracker.example.org", isWorking: true, note: nil)]
        var second = try one(2, "Linux image", .sharing, 1_400_000_000)
        second.up = 300_000
        second.uploaded = 700_000_000
        tool.show(first.hash)
        report(first, second, try one(3, "Paused one", .paused, 20_000_000))
        try window("list")
        tool.stop()
    }
}
