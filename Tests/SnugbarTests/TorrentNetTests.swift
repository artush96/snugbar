import Foundation
import Network
import SnugbarCore
import Testing

@testable import Snugbar

/// Small servers on this Mac take the place of the internet.
@MainActor
@Suite(.serialized)
struct TorrentNetTests {
    private let hash = InfoHash(of: [1])
    private let peer: [UInt8] = [93, 184, 216, 34, 0, 80]
    private var request: TrackerRequest {
        TrackerRequest(
            hash: hash, id: Array("-SB0100-abcdefghijkl".utf8), port: 50_000, uploaded: 1, downloaded: 2,
            left: 3, event: .started, key: 7)
    }

    /// Answers each question with the next text.
    @MainActor
    private final class Server {
        let listener: NWListener
        var questions: [String] = []
        var answers: [[UInt8]]
        var port: Int { Int(listener.port?.rawValue ?? 0) }

        init(_ answers: [[UInt8]]) throws {
            self.answers = answers
            let way = NWParameters.tcp
            way.requiredInterfaceType = .loopback
            listener = try NWListener(using: way)
            listener.newConnectionHandler = { connection in
                connection.start(queue: .main)
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, _ in
                    MainActor.assumeIsolated {
                        self.questions.append(String(decoding: data ?? Data(), as: UTF8.self))
                        guard !self.answers.isEmpty else { return connection.cancel() }
                        connection.send(
                            content: Data(self.answers.removeFirst()), isComplete: true,
                            completion: .contentProcessed { _ in })
                    }
                }
            }
            listener.start(queue: .main)
        }
        func ready() async {
            for _ in 0..<200 where port == 0 { try? await Task.sleep(for: .milliseconds(10)) }
        }
    }

    private func ask(_ address: String, _ way: NetWay = NetWay(allowsHome: true)) async -> TrackerAnswer? {
        let call = TrackerCall(way)
        return await withCheckedContinuation { done in
            call.ask(address, request) { done.resume(returning: $0) }
        }
    }

    @Test func aWebTrackerIsAskedAndFollowed() async throws {
        let body = Bencode.dict(["interval": .int(900), "peers": .bytes(peer)]).encoded
        let good = Array("HTTP/1.1 200 OK\r\nContent-Length: \(body.count)\r\n\r\n".utf8) + body
        let server = try Server([
            Array("HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:1/x\r\nContent-Length: 0\r\n\r\n".utf8),
            good,
        ])
        await server.ready()
        server.answers[0] = Array(
            "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:\(server.port)/two\r\nContent-Length: 0\r\n\r\n"
                .utf8)
        let answer = await ask("http://127.0.0.1:\(server.port)/announce?pass=1")
        #expect(answer?.peers.count == 1 && answer?.interval == 900)
        #expect(server.questions.count == 2)
        #expect(server.questions.first?.hasPrefix("GET /announce?pass=1&info_hash=%") == true)
        #expect(server.questions.first?.contains("\r\nHost: 127.0.0.1:\(server.port)\r\n") == true)
        // Real torrents can't reach servers at home, and nothing is asked without the VPN.
        #expect(await ask("http://127.0.0.1:\(server.port)/announce", NetWay()) == nil)
        let closed = NetWay(allowsHome: true)
        closed.onlyVPN = true
        #expect(await ask("http://127.0.0.1:\(server.port)/announce", closed) == nil)
        #expect(await ask("http://127.0.0.1:\(server.port)/a b") == nil)
        #expect(await ask("file:///etc/passwd") == nil)
        #expect(server.questions.count == 2)
        server.listener.cancel()
    }

    @Test func aShortMessageTrackerIsAsked() async throws {
        let number = Int.random(in: 40_000...49_000)
        let server = DatagramPort()
        #expect(server.open(number, interface: nil))
        var sizes: [Int] = []
        server.onMessage = { data, from in
            sizes.append(data.count)
            if data.count == 16 {
                // Somebody else's answer first. It must be ignored.
                server.send([0, 0, 0, 0, 1, 1, 1, 1] + Array(1...8), to: from)
                server.send([0, 0, 0, 0] + data[12..<16] + Array(1...8), to: from)
            } else if Array(data[0..<8]) == Array(1...8) {
                server.send(
                    [0, 0, 0, 1] + data[12..<16] + [0, 0, 3, 132, 0, 0, 0, 1, 0, 0, 0, 2] + self.peer,
                    to: from)
            }
        }
        let answer = await ask("udp://127.0.0.1:\(number)/announce")
        #expect(answer?.peers.count == 1 && answer?.interval == 900 && answer?.seeds == 2)
        #expect(sizes == [16, 98])
        server.close()
    }

    @Test func sharersAreFoundWithoutATracker() async throws {
        let numbers = (0..<3).map { Int.random(in: 40_000...43_000) + $0 * 3_000 }
        let (keeper, asker) = (NodeNet(id: Array(repeating: 3, count: 20)), NodeNet())
        keeper.open(numbers[0], interface: nil)
        let node = Node(
            id: Array(repeating: 3, count: 20),
            address: try #require(PeerAddress(host: "127.0.0.1", port: numbers[0])))
        asker.open(numbers[1], interface: nil, known: [node])
        #expect(keeper.isOpen && asker.isOpen)
        func wait(until isDone: () -> Bool) async {
            for _ in 0..<300 where !isDone() { try? await Task.sleep(for: .milliseconds(10)) }
        }
        await wait { asker.known == [node] }
        #expect(asker.known == [node])
        asker.search(hash, port: 50_000) { _ in }
        await wait { !keeper.sharers(of: hash).isEmpty }
        #expect(keeper.sharers(of: hash) == [PeerAddress(host: "127.0.0.1", port: 50_000)])

        // Without the ticket nobody can be named, and damaged messages change nothing.
        let stranger = DatagramPort()
        var answers = 0
        stranger.onMessage = { _, _ in answers += 1 }
        #expect(stranger.open(numbers[2], interface: nil))
        let wrong = InfoHash(of: [2])
        let forged = Bencode.dict([
            "t": .text("a"), "y": .text("q"), "q": .text("announce_peer"),
            "a": .dict([
                "id": .bytes(Array(repeating: 9, count: 20)), "info_hash": .bytes(wrong.bytes),
                "port": .int(1), "token": .bytes(Array(repeating: 0, count: 8)),
            ]),
        ])
        for data in [forged.encoded, [], Array("d1:t".utf8), Array(repeating: 100, count: 1400)] {
            stranger.send(data, to: node.address)
        }
        let ping = Bencode.dict([
            "t": .text("b"), "y": .text("q"), "q": .text("ping"),
            "a": .dict(["id": .bytes(Array(repeating: 9, count: 20))]),
        ])
        stranger.send(ping.encoded, to: node.address)
        await wait { answers > 0 }
        #expect(answers == 1 && keeper.sharers(of: wrong).isEmpty)
        for net in [keeper, asker] { net.close() }
        stranger.close()
    }
}
