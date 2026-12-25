import Darwin
import Foundation
import SnugbarCore

/// Finds others who share a torrent without a tracker, together with many other computers.
@MainActor
final class NodeNet {
    private static let starts = [
        ("router.bittorrent.com", 6881), ("dht.transmissionbt.com", 6881), ("router.utorrent.com", 6881),
    ]
    private static let patience: TimeInterval = 5
    private static let mostSharers = 100
    private static let mostHashes = 500
    /// Answers per second, so nobody can use this Mac to flood someone.
    private static let mostAnswers = 50

    private struct Question {
        let node: Node?
        let address: PeerAddress
        let sent: Date
        let search: UUID?
    }
    private struct Search {
        var nodes: NodeSearch
        let port: Int
        let found: ([PeerAddress]) -> Void
    }

    private let port = DatagramPort()
    private var table: NodeTable
    private var questions: [[UInt8]: Question] = [:]
    private var searches: [UUID: Search] = [:]
    private var sharers: [InfoHash: [PeerAddress: Date]] = [:]
    private var secret = SymmetricSecret()
    private var answers = 0
    private(set) var isOpen = false
    private var lastStart = Date.distantPast
    private var lastPing = Date.distantPast

    init(id: [UInt8] = (0..<20).map { _ in .random(in: 0...255) }) {
        table = NodeTable(own: id)
        port.onMessage = { [weak self] in self?.received($0, from: $1) }
    }

    func open(_ number: Int, interface: Int?, known: [Node] = []) {
        isOpen = port.open(number, interface: interface)
        for node in known.prefix(50) { ask(node, "ping", [:]) }
    }

    func close() {
        port.close()
        isOpen = false
        questions = [:]
        searches = [:]
    }

    func sharers(of hash: InfoHash) -> [PeerAddress] { Array((sharers[hash] ?? [:]).keys) }

    /// To start faster next time.
    var known: [Node] { table.all }

    func tick(_ now: Date) {
        guard isOpen else { return }
        answers = 0
        secret.renew(now)
        for (key, question) in questions where now.timeIntervalSince(question.sent) > Self.patience {
            questions[key] = nil
            if let node = question.node { table.failed(node.id) }
            if let id = question.search {
                searches[id]?.nodes.failed(question.address)
                goOn(id)
            }
        }
        if table.all.count < 8, now.timeIntervalSince(lastStart) > 30 {
            lastStart = now
            begin()
        }
        if now.timeIntervalSince(lastPing) > 5 {
            lastPing = now
            if let quiet = table.quietest(before: now - 900) { ask(quiet, "ping", [:]) }
        }
    }

    /// The first ones are asked by name.
    private func begin() {
        for (host, port) in Self.starts {
            Task {
                guard let address = await Self.address(of: host, port) else { return }
                query(address, "find_node", ["target": .bytes(table.own)], node: nil, search: nil)
            }
        }
        for node in table.all { ask(node, "find_node", ["target": .bytes(table.own)]) }
    }

    nonisolated private static func address(of host: String, _ port: Int) async -> PeerAddress? {
        await Task.detached {
            var hints = addrinfo()
            hints.ai_family = AF_INET
            hints.ai_socktype = SOCK_DGRAM
            var list: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, nil, &hints, &list) == 0, let first = list else { return nil }
            defer { freeaddrinfo(list) }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard
                getnameinfo(
                    first.pointee.ai_addr, first.pointee.ai_addrlen, &text, socklen_t(text.count), nil, 0,
                    NI_NUMERICHOST) == 0
            else { return nil }
            let name = String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            return PeerAddress(host: name, port: port)
        }.value
    }

    /// - Parameter port: where others can reach us. They are told that we share it, too.
    func search(_ hash: InfoHash, port: Int, _ found: @escaping ([PeerAddress]) -> Void) {
        guard isOpen, !searches.values.contains(where: { $0.nodes.target == hash.bytes }) else { return }
        let id = UUID()
        let nodes = NodeSearch(hash.bytes, from: table.closest(to: hash.bytes, count: 16))
        searches[id] = Search(nodes: nodes, port: port, found: found)
        goOn(id)
    }

    private func goOn(_ id: UUID) {
        guard var search = searches[id] else { return }
        let next = search.nodes.next()
        searches[id] = search
        for node in next {
            query(
                node.address, "get_peers", ["info_hash": .bytes(search.nodes.target)], node: node, search: id)
        }
        guard search.nodes.isOver else { return }
        searches[id] = nil
        for (address, ticket) in search.nodes.tickets.prefix(16) {
            query(
                address, "announce_peer",
                [
                    "info_hash": .bytes(search.nodes.target), "port": .int(search.port),
                    "token": .bytes(ticket), "implied_port": .int(0),
                ], node: nil, search: nil)
        }
    }

    private func ask(_ node: Node, _ name: String, _ values: [String: Bencode]) {
        query(node.address, name, values, node: node, search: nil)
    }

    private func query(
        _ address: PeerAddress, _ name: String, _ values: [String: Bencode], node: Node?, search: UUID?
    ) {
        let key: [UInt8] = (0..<4).map { _ in .random(in: 0...255) }
        questions[key] = Question(node: node, address: address, sent: .now, search: search)
        var values = values
        values["id"] = .bytes(table.own)
        send(["t": .bytes(key), "y": .text("q"), "q": .text(name), "a": .dict(values)], to: address)
    }

    private func send(_ message: [String: Bencode], to address: PeerAddress) {
        port.send(Bencode.dict(message).encoded, to: address)
    }

    private func received(_ data: [UInt8], from address: PeerAddress) {
        guard let message = Bencode.parse(data), let key = message["t"]?.bytes, key.count <= 32 else {
            return
        }
        switch message["y"]?.text {
        case "r":
            guard let question = questions[key], question.address == address, let values = message["r"],
                let id = values["id"]?.bytes, id.count == 20
            else { return }
            questions[key] = nil
            table.add(Node(id: id, address: address), now: .now)
            let nodes = Node.list(values["nodes"]?.bytes ?? [])
            if let search = question.search {
                searches[search]?.nodes.answered(address, nodes: nodes, ticket: values["token"]?.bytes)
                let found = (values["values"]?.list ?? []).compactMap(\.bytes)
                    .flatMap { $0.count == 6 ? PeerAddress.list($0) : [] }
                if !found.isEmpty { searches[search]?.found(found) }
                goOn(search)
            } else if table.all.count < 64 {
                // Get to know a few more.
                for node in nodes.prefix(4) { ask(node, "ping", [:]) }
            }
        case "e":
            guard let question = questions[key], question.address == address else { return }
            questions[key] = nil
            if let search = question.search {
                searches[search]?.nodes.failed(address)
                goOn(search)
            }
        case "q":
            answers += 1
            guard answers <= Self.mostAnswers, let name = message["q"]?.text, let values = message["a"],
                let id = values["id"]?.bytes, id.count == 20
            else { return }
            answer(name, values, key: key, from: address)
        default: return
        }
    }

    private func answer(_ name: String, _ values: Bencode, key: [UInt8], from address: PeerAddress) {
        var answer: [String: Bencode] = ["id": .bytes(table.own)]
        func nodes(_ target: [UInt8]) -> Bencode { .bytes(table.closest(to: target).flatMap(\.compact)) }
        switch name {
        case "ping": break
        case "find_node":
            guard let target = values["target"]?.bytes, target.count == 20 else { return }
            answer["nodes"] = nodes(target)
        case "get_peers":
            guard let hash = values["info_hash"]?.bytes.flatMap(InfoHash.init) else { return }
            answer["nodes"] = nodes(hash.bytes)
            answer["token"] = .bytes(secret.ticket(for: address.host))
            let others = (sharers[hash] ?? [:]).keys.prefix(50).compactMap(\.compact)
            if !others.isEmpty { answer["values"] = .list(others.map(Bencode.bytes)) }
        case "announce_peer":
            guard let hash = values["info_hash"]?.bytes.flatMap(InfoHash.init),
                let port = values["port"]?.int,
                let ticket = values["token"]?.bytes, secret.isRight(ticket, for: address.host)
            else { return }
            let isImplied = values["implied_port"]?.int == 1
            guard let sharer = PeerAddress(host: address.host, port: isImplied ? address.port : port) else {
                return
            }
            remember(sharer, hash)
        default:
            return send(
                [
                    "t": .bytes(key), "y": .text("e"),
                    "e": .list([.int(204), .text("Method Unknown")]),
                ], to: address)
        }
        send(["t": .bytes(key), "y": .text("r"), "r": .dict(answer)], to: address)
    }

    private func remember(_ sharer: PeerAddress, _ hash: InfoHash) {
        guard sharers[hash] != nil || sharers.count < Self.mostHashes else { return }
        var list = (sharers[hash] ?? [:]).filter { $0.value.timeIntervalSinceNow > -1800 }
        if list.count < Self.mostSharers { list[sharer] = .now }
        sharers[hash] = list
    }
}

/// Proves that someone who says to share a torrent really has the address it comes from.
struct SymmetricSecret {
    private var now = UInt64.random(in: 0...UInt64.max)
    private var before = UInt64.random(in: 0...UInt64.max)
    private var changed = Date.now

    mutating func renew(_ time: Date) {
        guard time.timeIntervalSince(changed) > 300 else { return }
        before = now
        now = .random(in: 0...UInt64.max)
        changed = time
    }
    private func made(_ secret: UInt64, _ host: String) -> [UInt8] {
        Array(InfoHash(of: Array("\(secret)|\(host)".utf8)).bytes.prefix(8))
    }
    func ticket(for host: String) -> [UInt8] { made(now, host) }
    func isRight(_ ticket: [UInt8], for host: String) -> Bool {
        ticket == made(now, host) || ticket == made(before, host)
    }
}
