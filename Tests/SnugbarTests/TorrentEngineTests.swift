import Foundation
import Network
import SnugbarCore
import Testing

@testable import Snugbar

/// Two engines on this Mac share with each other. Nothing goes to the internet.
@MainActor
@Suite(.serialized)
struct TorrentEngineTests {
    private let mac = TemporaryMac()
    private let content = (0..<1_500_000).map { UInt8(truncatingIfNeeded: ($0 &* 2_654_435_761) >> 13) }
    private let sizes = [("one.bin", 700_000), ("none", 0), ("in/two.bin", 800_000)]

    private func torrent() throws -> TorrentSource {
        let piece = 65_536
        var hashes: [UInt8] = []
        for start in stride(from: 0, to: content.count, by: piece) {
            hashes += InfoHash(of: Array(content[start..<min(start + piece, content.count)])).bytes
        }
        let files = sizes.map { path, size in
            Bencode.dict([
                "length": .int(size), "path": .list(path.split(separator: "/").map { .text(String($0)) }),
            ])
        }
        let info = Bencode.dict([
            "name": .text("Film"), "piece length": .int(piece), "pieces": .bytes(hashes),
            "files": .list(files),
        ])
        return try #require(TorrentSource(file: Bencode.dict(["info": info]).encoded))
    }

    private func engine(_ name: String) -> (engine: TorrentEngine, folder: String) {
        let engine = TorrentEngine(folder: mac.data.appending(path: name), isLocal: true)
        engine.start()
        engine.run(.settings(EngineSettings()))
        let folder = mac.home + "/Downloads/" + name
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        return (engine, folder)
    }

    private func wait(_ seconds: Double = 20, until isDone: () -> Bool) async {
        for _ in 0..<Int(seconds * 50) where !isDone() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private func write(_ content: [UInt8], in folder: String) throws {
        var place = 0
        for (path, size) in sizes {
            try mac.write(folder + "/Film/" + path, Data(content[place..<place + size]))
            place += size
        }
    }

    /// An engine that has everything.
    private func sharer(_ source: TorrentSource) async throws -> TorrentEngine {
        let (engine, folder) = engine("sharer")
        try write(content, in: folder)
        engine.run(.add(source, folder: folder, priorities: nil, isInOrder: false, isPaused: true))
        // Its files were there before, so they are found by checking.
        let task = try #require(engine.task(source.hash))
        #expect(task.record.root == "Film 2")
        engine.run(.remove(source.hash))
        let saved = TorrentRecord(source: source, folder: folder, root: "Film", isPaused: true)
        try Files.writePrivately(
            JSONEncoder().encode(saved), to: mac.data.appending(path: "sharer/\(source.hash.hex).json"))
        engine.stop()
        let again = TorrentEngine(folder: mac.data.appending(path: "sharer"), isLocal: true)
        again.start()
        again.run(.settings(EngineSettings()))
        again.run(.check(source.hash))
        await wait { again.task(source.hash)?.isDone == true && again.task(source.hash)?.isChecking == false }
        #expect(again.task(source.hash)?.isDone == true)
        again.run(.start(source.hash))
        return again
    }

    private func address(_ engine: TorrentEngine) throws -> PeerAddress {
        try #require(PeerAddress(host: "127.0.0.1", port: engine.port))
    }

    @Test func aMagnetLinkBecomesTheSameFiles() async throws {
        let source = try torrent()
        let sharer = try await sharer(source)
        let (loader, folder) = engine("loader")
        var finished: [InfoHash] = []
        loader.onFinished = { finished.append($0) }
        var link = source
        link.info = nil
        loader.run(.add(link, folder: folder, priorities: nil, isInOrder: true, isPaused: false))
        #expect(loader.task(source.hash)?.info == nil)
        await wait(3) { sharer.task(source.hash)?.isRunning == true }
        try await Task.sleep(for: .milliseconds(1200))
        loader.task(source.hash)?.add([try address(sharer)])
        await wait { !finished.isEmpty }
        #expect(finished == [source.hash])
        var place = 0
        for (path, size) in sizes {
            let file = URL(filePath: folder + "/Film/" + path)
            #expect(try Data(contentsOf: file) == Data(content[place..<place + size]), "\(path)")
            #expect(getxattr(file.path(percentEncoded: false), "com.apple.quarantine", nil, 0, 0, 0) > 0)
            place += size
        }
        let state = try #require(loader.report.torrents.first)
        #expect(state.name == "Film" && state.progress == 1 && state.downloaded >= content.count)
        #expect(sharer.report.torrents.first?.uploaded ?? 0 >= content.count)

        // After a new start it goes on, and nothing is loaded again.
        loader.stop()
        let again = TorrentEngine(folder: mac.data.appending(path: "loader"), isLocal: true)
        again.start()
        #expect(again.task(source.hash)?.isDone == true)
        again.stop()
        sharer.stop()
    }

    @Test func wrongDataIsNeverWritten() async throws {
        let source = try torrent()
        let sharer = try await sharer(source)
        // The files change behind its back.
        try write(content.map { $0 ^ 1 }, in: mac.home + "/Downloads/sharer")
        let (loader, folder) = engine("loader")
        loader.run(.add(source, folder: folder, priorities: nil, isInOrder: false, isPaused: false))
        try await Task.sleep(for: .milliseconds(1200))
        loader.task(source.hash)?.add([try address(sharer)])
        await wait(8) { loader.report.torrents.first?.downloaded ?? 0 > 0 }
        try await Task.sleep(for: .milliseconds(500))
        let state = try #require(loader.report.torrents.first)
        #expect(state.downloaded > 0 && state.done == 0 && state.peers == 0)
        #expect(!FileManager.default.fileExists(atPath: folder + "/Film/one.bin"))
        loader.stop()
        sharer.stop()
    }

    @Test func aFileOfTheSameNameIsLeftAlone() async throws {
        let source = try torrent()
        let (engine, folder) = engine("loader")
        try mac.write(folder + "/Film", Data("mine".utf8))
        engine.run(.add(source, folder: folder, priorities: nil, isInOrder: false, isPaused: true))
        #expect(engine.report.torrents.first?.root == "Film 2")
        let info = try #require(engine.task(source.hash)?.info)
        let disk = TorrentDisk(info, folder: folder, root: "Film 2")
        #expect(await disk.write(Array(content[0..<65_536]), piece: 0) == nil)
        #expect(await disk.isRight(0))
        #expect(await !disk.isRight(1))
        #expect(try Data(contentsOf: URL(filePath: folder + "/Film")) == Data("mine".utf8))
        engine.stop()
    }

    @Test func withoutTheVPNNothingRuns() async throws {
        let source = try torrent()
        let (engine, folder) = engine("loader")
        engine.run(.add(source, folder: folder, priorities: nil, isInOrder: false, isPaused: false))
        await wait { engine.task(source.hash)?.isRunning == true }
        var settings = EngineSettings()
        settings.onlyVPN = true
        engine.run(.settings(settings))
        // The monitor doesn't run in tests, so there never is a VPN.
        #expect(engine.report.torrents.first?.status == .noVPN)
        #expect(engine.call(try address(engine)) == nil && !engine.mayCall)
        try await Task.sleep(for: .milliseconds(1200))
        #expect(engine.task(source.hash)?.isRunning == false)
        engine.stop()
    }

    @Test func theProcessAnswersAndEndsByItself() async throws {
        let process = TorrentProcess(
            folder: mac.data.appending(path: "apart"), program: ArchiveProgram.ownProgram)
        var report: TorrentReport?
        process.onReport = { report = $0 }
        #expect(process.start())
        let source = try torrent()
        process.send(
            .add(source, folder: mac.home + "/Downloads", priorities: nil, isInOrder: false, isPaused: true))
        await wait { report?.torrents.isEmpty == false }
        #expect(report?.torrents.first?.name == "Film" && report?.torrents.first?.status == .paused)
        process.stop()
        #expect(!process.isRunning)
        let saved = mac.data.appending(path: "apart/\(source.hash.hex).json").path(percentEncoded: false)
        #expect(FileManager.default.fileExists(atPath: saved))
    }
}
