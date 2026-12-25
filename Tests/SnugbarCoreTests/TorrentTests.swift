import Foundation
import Testing

@testable import SnugbarCore

/// A torrent with invented contents.
func madeTorrent(
    _ content: [UInt8], piece: Int = 32_768, name: String = "Film", files: [(String, Int)]? = nil,
    isPrivate: Bool = false
) -> [UInt8] {
    var hashes: [UInt8] = []
    for start in stride(from: 0, to: content.count, by: piece) {
        hashes += InfoHash(of: Array(content[start..<min(start + piece, content.count)])).bytes
    }
    var info: [String: Bencode] = [
        "name": .text(name), "piece length": .int(piece), "pieces": .bytes(hashes),
    ]
    if let files {
        info["files"] = .list(
            files.map { path, size in
                .dict([
                    "length": .int(size),
                    "path": .list(path.components(separatedBy: "/").map(Bencode.text)),
                ])
            })
    } else {
        info["length"] = .int(content.count)
    }
    if isPrivate { info["private"] = .int(1) }
    return Bencode.dict([
        "announce": .text("udp://tracker.example:80"), "info": .dict(info), "note": .int(1),
    ]).encoded
}

struct TorrentTests {
    private let content = (0..<100_000).map { UInt8(truncatingIfNeeded: ($0 &* 2_654_435_761) >> 13) }

    @Test func bencodeSurvivesDamage() {
        let value = Bencode.dict(["b": .list([.int(-3), .text("x")]), "a": .bytes([0, 255])])
        #expect(value.encoded == Array("d1:a2:".utf8) + [0, 255] + Array("1:bli-3e1:xee".utf8))
        #expect(Bencode.parse(value.encoded) == value)
        for text in [
            "", "i", "ie", "i--1e", "5:abc", "-1:a", "99999999999999999999:", "l", "d1:a", "di1ei2ee", "x",
        ] {
            #expect(Bencode.parse(Array(text.utf8)) == nil, "\(text)")
        }
        #expect(Bencode.parse(Array(repeating: UInt8(ascii: "l"), count: 100_000)) == nil)
        // Every way to cut it off, and every wrong byte.
        let whole = madeTorrent(Array(content.prefix(40_000)))
        for end in 0..<min(whole.count, 200) { _ = TorrentSource(file: Array(whole[..<end])) }
        for place in 0..<min(whole.count, 200) {
            var damaged = whole
            damaged[place] ^= 0x15
            _ = TorrentSource(file: damaged)
        }
    }

    @Test func aTorrentFileIsRead() throws {
        let file = madeTorrent(content, files: [("a.txt", 40_000), ("empty", 0), ("deep/b.bin", 60_000)])
        let source = try #require(TorrentSource(file: file))
        let info = try #require(source.info.flatMap(TorrentInfo.init))
        #expect(info.hash == source.hash && info.pieces == 4 && info.size == 100_000)
        #expect(info.files.map(\.path) == ["Film/a.txt", "Film/empty", "Film/deep/b.bin"])
        #expect(info.length(of: 3) == 100_000 - 3 * 32_768)
        #expect(info.pieces(of: info.files[0]) == 0..<2 && info.pieces(of: info.files[2]) == 1..<4)
        let parts = info.parts(offset: 39_990, count: 20)
        #expect(parts.map(\.file) == [0, 2] && parts[1].range == 10..<20 && parts[1].offset == 0)
        #expect(info.isRight(Array(content[32_768..<65_536]), piece: 1))
        #expect(!info.isRight(Array(content[0..<32_768]), piece: 1) && !info.isRight([], piece: 9))
        #expect(source.trackers == [["udp://tracker.example:80"]])
    }

    @Test func namesStayInTheFolder() throws {
        let file = madeTorrent(
            content, name: "../../evil",
            files: [("../../../.ssh/key", 50_000), ("A.txt", 10_000), ("a.TXT", 40_000)])
        let info = try #require(TorrentSource(file: file)?.info.flatMap(TorrentInfo.init))
        for file in info.files {
            let parts = file.path.split(separator: "/", omittingEmptySubsequences: false)
            #expect(!parts.contains { $0.isEmpty || $0.hasPrefix(".") }, "\(file.path)")
        }
        #expect(Set(info.files.map { $0.path.lowercased() }).count == 3)
        #expect(SafeName.part("") == "_" && SafeName.part("a/b:c") == "a_b_c")
        #expect(SafeName.part("photo\u{202E}gpj.app") == "photo_gpj.app")
        #expect(SafeName.part(String(repeating: "é", count: 300) + ".mkv").utf8.count <= 200)
        #expect(SafeName.part(String(repeating: "é", count: 300) + ".mkv").hasSuffix(".mkv"))
    }

    @Test func wrongSizesAreRefused() {
        func info(_ change: (inout [String: Bencode]) -> Void) -> TorrentInfo? {
            var values = Bencode.parse(madeTorrent(content))?["info"]?.dict ?? [:]
            change(&values)
            return TorrentInfo(Bencode.dict(values).encoded)
        }
        #expect(info { _ in } != nil)
        #expect(info { $0["length"] = .int(-5) } == nil)
        #expect(info { $0["length"] = .int(500_000) } == nil)
        #expect(info { $0["piece length"] = .int(0) } == nil)
        #expect(info { $0["pieces"] = .bytes([1, 2, 3]) } == nil)
        #expect(
            info {
                $0["length"] = nil
                $0["files"] = .list(
                    (0..<20).map { _ in
                        .dict(["length": .int(999_999_999_999_999_999), "path": .list([.text("a")])])
                    })
            } == nil)
    }

    @Test func magnetLinksAreRead() throws {
        let hex = "c12fe1c06bba254a9dc9f519b335aa7c1367a88a"
        let link = try #require(
            TorrentSource(
                magnet:
                    "magnet:?xt=urn:btih:\(hex)&dn=Some+Film%2F2&tr=udp%3A%2F%2Ft.example%3A1&tr=file:///etc")
        )
        #expect(link.hash.hex == hex && link.name == "Some Film_2" && link.info == nil)
        #expect(link.trackers == [["udp://t.example:1"]])
        #expect(TorrentSource(magnet: link.magnet)?.hash == link.hash)
        #expect(TorrentSource(magnet: link.magnet)?.trackers == link.trackers)
        let short = "YEX6DQDLXISUVHOJ6UM3GNNKPQJWPKEK"
        #expect(TorrentSource(magnet: "magnet:?xt=urn:btih:\(short)")?.hash.hex == hex)
        for bad in ["", "https://a.b", "magnet:?dn=x", "magnet:?xt=urn:btih:123"] {
            #expect(TorrentSource(magnet: bad) == nil)
        }
    }

    @Test func messagesAreCutAndRead() throws {
        let messages: [PeerMessage] = [
            .keepAlive, .choke, .unchoke, .interested, .notInterested, .have(7), .bitfield([1, 2]),
            .request(BlockID(piece: 1, offset: 16_384, length: 100)), .piece(3, offset: 0, data: [9, 8]),
            .cancel(BlockID(piece: 1, offset: 0, length: 1)), .port(6881), .extended(3, [1]),
        ]
        var inbox = PeerInbox()
        var got: [PeerMessage] = []
        // One byte after the other.
        for byte in messages.flatMap(\.encoded) {
            inbox.add([byte])
            while let next = try inbox.next() { got.append(next) }
        }
        #expect(got == messages)
        inbox.add([255, 255, 255, 255, 1])
        #expect(throws: PeerInbox.Failure.damaged) { try inbox.next() }
        var short = PeerInbox()
        short.add([0, 0, 0, 2, 4, 1])
        #expect(throws: PeerInbox.Failure.damaged) { try short.next() }
        let hello = PeerHello(hash: InfoHash(of: [1]), id: Array(repeating: 5, count: 20), hasDHT: true)
        #expect(PeerHello(hello.encoded) == hello && hello.encoded.count == 68)
    }

    @Test func pieceListsFitTheirTorrent() {
        #expect(PieceSet(10, [0xFF, 0xC0])?.isFull == true)
        #expect(PieceSet(10, [0xFF, 0xE0]) == nil && PieceSet(10, [0xFF]) == nil)
        var set = PieceSet(10)
        set.insert(9)
        set.insert(9)
        set.insert(50)
        #expect(set.count == 1 && set.bytes == [0, 0x40] && !set.has(-1))
    }

    @Test func nobodyCanSendUsToDevicesAtHome() {
        func one(_ bytes: [UInt8]) -> Int { PeerAddress.list(bytes + [0x1A, 0xE1]).count }
        #expect(one([93, 184, 216, 34]) == 1)
        for home in [
            [127, 0, 0, 1], [192, 168, 1, 1], [10, 0, 0, 1], [172, 20, 0, 1], [169, 254, 1, 1], [0, 0, 0, 0],
            [239, 1, 1, 1],
        ] as [[UInt8]] {
            #expect(one(home) == 0)
        }
        #expect(PeerAddress.list([93, 184, 216, 34, 0, 0]).isEmpty)
        #expect(PeerAddress.list(Array(repeating: 0, count: 15) + [1, 1, 1], isIPv6: true).isEmpty)
        let open = [0x20, 0x01, 0x0D, 0xB8] + Array(repeating: UInt8(0), count: 12)
        #expect(PeerAddress.list(open + [0, 80], isIPv6: true).first?.host == "2001:db8:0:0:0:0:0:0")
    }
}

struct PiecePickerTests {
    private let content = [UInt8](repeating: 7, count: 32_768 * 8)
    private func picker(_ files: [(String, Int)]? = nil) -> PiecePicker {
        let info = TorrentSource(file: madeTorrent(content, files: files))!.info.flatMap(TorrentInfo.init)!
        return PiecePicker(info, have: PieceSet(info.pieces))
    }
    private let all = PieceSet(8, [0xFF])!

    @Test func rareOnesComeFirstAndNothingTwice() {
        var picker = picker()
        picker.seen(all)
        picker.seen(PieceSet(8, [0b1110_1111])!)
        let first = picker.pick(from: all, count: 2, except: [])
        #expect(first.map(\.piece) == [3, 3])
        let more = picker.pick(from: all, count: 14, except: Set(first))
        #expect(Set(first + more).count == 16)
        // Close to the end another one may be asked for the same.
        let again = picker.pick(from: all, count: 4, except: [])
        #expect(again.count == 4)
        picker.giveBack(first)
        #expect(picker.pick(from: PieceSet(8, [0b0001_0000])!, count: 5, except: []).count == 2)
    }

    @Test func aPieceIsWholeAfterAllItsParts() {
        var picker = picker()
        picker.isInOrder = true
        let blocks = picker.pick(from: all, count: 2, except: [])
        #expect(blocks.map(\.piece) == [0, 0])
        let part = [UInt8](repeating: 7, count: 16_384)
        #expect(picker.received(0, offset: 0, part) == nil)
        #expect(picker.received(0, offset: 0, part) == nil)
        #expect(picker.received(0, offset: 5, part) == nil && picker.received(0, offset: 16_384, [1]) == nil)
        #expect(picker.received(5, offset: 0, part) == nil)
        let whole = picker.received(0, offset: 16_384, part)
        #expect(whole?.count == 32_768)
        picker.finished(0, isRight: false)
        #expect(!picker.have.has(0) && picker.pick(from: all, count: 1, except: []).first?.piece == 0)
        picker.finished(0, isRight: true)
        #expect(picker.have.has(0) && picker.doneSize == 32_768)
    }

    @Test func onlyChosenFilesAreLoaded() {
        var picker = picker([("a", 40_000), ("b", 32_768 * 8 - 40_000)])
        picker.set(.skip, for: [1])
        #expect(picker.isWanted(1) && !picker.isWanted(2) && picker.wantedSize == 65_536)
        picker.finished(0, isRight: true)
        #expect(!picker.isDone)
        picker.finished(1, isRight: true)
        #expect(picker.isDone && picker.done(of: picker.info.files[0]) == 40_000)
        #expect(picker.done(of: picker.info.files[1]) == 65_536 - 40_000)
        #expect(picker.pick(from: all, count: 5, except: []).isEmpty && !picker.isInteresting(all))
        picker.set(.high, for: [1, 77])
        #expect(!picker.isDone)
    }
}

struct TorrentNetRulesTests {
    @Test func trackersAreAskedAndUnderstood() throws {
        let request = TrackerRequest(
            hash: InfoHash(Array(0..<20))!, id: Array("-SB0100-abcdefghijkl".utf8), port: 5, uploaded: 1,
            downloaded: 2, left: 3, event: .started, key: 255)
        #expect(request.query.hasPrefix("info_hash=%00%01%02") && request.query.contains("key=ff"))
        #expect(request.query.hasSuffix("&event=started"))
        let ticket = TrackerRequest.ticket([0, 0, 0, 0, 0, 0, 0, 9] + Array(1...8), for: 9)
        #expect(
            ticket == Array(1...8)
                && TrackerRequest.ticket([0, 0, 0, 0, 0, 0, 0, 8] + Array(1...8), for: 9) == nil)
        #expect(request.announce(ticket ?? [], 4).count == 98 && TrackerRequest.connect(1).count == 16)
        let peer: [UInt8] = [93, 184, 216, 34, 0, 80]
        let http = Bencode.dict([
            "interval": .int(5), "complete": .int(3), "peers": .bytes(peer), "incomplete": .int(1),
        ])
        let answer = try #require(TrackerAnswer(http: http.encoded))
        #expect(answer.peers.map(\.port) == [80] && answer.interval == 60 && answer.seeds == 3)
        let list = Bencode.dict([
            "peers": .list([
                .dict(["ip": .text("93.184.216.34"), "port": .int(1)]),
                .dict(["ip": .text("router.local"), "port": .int(1)]),
                .dict(["ip": .text("127.0.0.1"), "port": .int(1)]),
            ])
        ])
        #expect(TrackerAnswer(http: list.encoded)?.peers.count == 1)
        #expect(TrackerAnswer(http: Array("d14:failure reason3:bade".utf8))?.failure == "bad")
        let udp: [UInt8] = [0, 0, 0, 1, 0, 0, 0, 4, 0, 0, 7, 8, 0, 0, 0, 1, 0, 0, 0, 2] + peer + [1]
        #expect(TrackerAnswer(udp: udp, for: 4)?.peers.count == 1 && TrackerAnswer(udp: udp, for: 5) == nil)
        #expect(TrackerAnswer(udp: [0, 0, 0, 1, 0, 0, 0, 4], for: 4) == nil)
    }

    @Test func answersOfWebServersAreCut() {
        func read(_ text: String, _ isClosed: Bool = false) -> HTTPAnswer? {
            HTTPAnswer(Array(text.utf8), isClosed: isClosed)
        }
        let head = "HTTP/1.1 200 OK\r\n"
        #expect(read(head + "Content-Length: 3\r\n\r\nabcd")?.body == Array("abc".utf8))
        #expect(read(head + "Content-Length: 9\r\n\r\nabc") == nil)
        #expect(read(head + "Content-Length: -9\r\n\r\nabc") == nil)
        #expect(read(head + "\r\nabc") == nil && read(head + "\r\nabc", true)?.body.count == 3)
        #expect(
            read(head + "Transfer-Encoding: chunked\r\n\r\n2\r\nab\r\n1;x\r\nc\r\n0\r\n\r\n")?.body
                == Array("abc".utf8))
        for bad in ["ffffffffffffffff\r\n", "zz\r\n", "-1\r\nab", "5\r\nab"] {
            #expect(read(head + "Transfer-Encoding: chunked\r\n\r\n" + bad) == nil)
        }
        #expect(read("HTTP/1.1 301 Moved\r\nLocation: http://b.c/\r\n\r\n", true)?.location == "http://b.c/")
        #expect(read("nonsense that is long enough\r\n\r\n", true) == nil)
    }

    private func node(_ first: UInt8, _ port: Int) -> Node {
        Node(
            id: [first] + Array(repeating: 1, count: 19),
            address: PeerAddress(host: "93.184.216.34", port: port)!)
    }

    @Test func theSearchGetsCloserAndEnds() {
        var table = NodeTable(own: Array(repeating: 0, count: 20))
        for number in 1...200 { table.add(node(UInt8(number), number), now: .now) }
        // Eight of each group.
        #expect(table.all.count <= 8 * 8 && table.all.count > 20)
        table.add(Node(id: table.own, address: node(1, 1).address), now: .now)
        #expect(!table.all.contains { $0.id == table.own })
        for _ in 0...2 { table.failed(node(1, 1).id) }
        #expect(!table.all.contains(node(1, 1)))

        let target = [UInt8(100)] + Array(repeating: 1, count: 19)
        var search = NodeSearch(target, from: [node(1, 1), node(200, 200)])
        let first = search.next()
        #expect(first.count == 2 && search.next().isEmpty && !search.isOver)
        search.answered(first[0].address, nodes: [node(100, 100)], ticket: [1])
        search.failed(first[1].address)
        #expect(search.next() == [node(100, 100)])
        search.answered(node(100, 100).address, nodes: [], ticket: nil)
        #expect(search.isOver && search.tickets.count == 1)
        #expect(Node.list(node(7, 7).compact) == [node(7, 7)] && Node.list([1, 2]).isEmpty)
    }

    @Test func speedStaysBelowItsLimit() {
        var limit = SpeedLimit(100_000)
        var sent = 0
        for step in 0..<400 {
            while limit.take(16_384, now: Double(step) / 20) { sent += 16_384 }
        }
        // 20 seconds.
        #expect((1_700_000...2_150_000).contains(sent))
        limit.rate = nil
        let isFree = limit.take(1 << 30, now: 21)
        #expect(isFree)
        var slow = SpeedLimit(5_000)
        let passed = (0..<100).count { slow.take(16_384, now: Double($0)) }
        #expect(passed > 20)
        var meter = SpeedMeter()
        for step in 0..<20 { meter.add(1000, now: Double(step) / 2) }
        #expect((1800...2400).contains(meter.speed(now: 9.5)) && meter.speed(now: 100) == 0)
    }

    @Test func settingsAreCarefulWithTheVPN() throws {
        func read(_ json: String) throws -> TorrentSettings {
            try JSONDecoder().decode(TorrentSettings.self, from: Data(json.utf8))
        }
        #expect(try read("{}") == TorrentSettings())
        #expect(try read(#"{"onlyVPN":"yes","down":7}"#).onlyVPN)
        #expect(try read(#"{"down":7,"up":0}"#).down == 0)
        var settings = TorrentSettings()
        settings.isSlow = true
        #expect(settings.engine(now: .now).down == 500_000 && settings.engine(now: .now).ratio == 1)
        settings.isSlow = false
        settings.ratio = 0
        #expect(settings.engine(now: .now).down == nil && settings.engine(now: .now).up == 100_000)
        #expect(settings.engine(now: .now).ratio == nil)
    }
}
