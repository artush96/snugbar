import Foundation

/// A computer that helps to find others without a tracker (the "DHT").
public struct Node: Hashable, Codable, Sendable {
    public let id: [UInt8]
    public let address: PeerAddress

    public init(id: [UInt8], address: PeerAddress) {
        self.id = id
        self.address = address
    }

    public static func list(_ data: [UInt8]) -> [Node] {
        guard data.count % 26 == 0 else { return [] }
        return stride(from: 0, to: data.count, by: 26).compactMap { start in
            PeerAddress.list(Array(data[start + 20..<start + 26])).first.map {
                Node(id: Array(data[start..<start + 20]), address: $0)
            }
        }
    }
    public var compact: [UInt8] { address.compact.map { id + $0 } ?? [] }

    static func distance(_ one: [UInt8], _ other: [UInt8]) -> [UInt8] { zip(one, other).map { $0 ^ $1 } }
    public static func isCloser(_ one: [UInt8], than other: [UInt8], to target: [UInt8]) -> Bool {
        distance(one, target).lexicographicallyPrecedes(distance(other, target))
    }
}

/// The ones we know, in groups by how close they are to us. Eight of each are enough.
public struct NodeTable: Sendable {
    static let perGroup = 8
    static let mostFailures = 2

    private struct Entry {
        var node: Node
        var seen: Date
        var failures = 0
    }

    public let own: [UInt8]
    private var groups: [[Entry]] = Array(repeating: [], count: 160)

    public init(own: [UInt8]) { self.own = own }

    private func group(_ id: [UInt8]) -> Int? {
        guard id.count == 20 else { return nil }
        for (place, byte) in Node.distance(own, id).enumerated() where byte != 0 {
            return place * 8 + byte.leadingZeroBitCount
        }
        // That's us.
        return nil
    }

    /// It answered.
    public mutating func add(_ node: Node, now: Date) {
        guard let group = group(node.id) else { return }
        if let place = groups[group].firstIndex(where: { $0.node.id == node.id }) {
            // Nobody takes the place of another one.
            guard groups[group][place].node == node else { return }
            groups[group][place].seen = now
            groups[group][place].failures = 0
        } else if groups[group].count < Self.perGroup {
            groups[group].append(Entry(node: node, seen: now))
        } else if let place = groups[group].firstIndex(where: { $0.failures > 0 }) {
            groups[group][place] = Entry(node: node, seen: now)
        }
    }

    public mutating func failed(_ id: [UInt8]) {
        guard let group = group(id), let place = groups[group].firstIndex(where: { $0.node.id == id })
        else { return }
        groups[group][place].failures += 1
        if groups[group][place].failures > Self.mostFailures { groups[group].remove(at: place) }
    }

    public var all: [Node] { groups.flatMap { $0.map(\.node) } }

    public func closest(to target: [UInt8], count: Int = 8) -> [Node] {
        Array(all.sorted { Node.isCloser($0.id, than: $1.id, to: target) }.prefix(count))
    }

    /// Who hasn't been heard of for the longest time, to see whether it still answers.
    public func quietest(before date: Date) -> Node? {
        groups.joined().filter { $0.seen < date }.min { $0.seen < $1.seen }?.node
    }
}

/// One search for those who share a torrent.
public struct NodeSearch: Sendable {
    static let atOnce = 4
    static let most = 120

    public let target: [UInt8]
    private var known: [Node] = []
    private var asked: Set<PeerAddress> = []
    private var waiting: Set<PeerAddress> = []
    /// Who answered, with the ticket that allows us to say that we share it too.
    public private(set) var tickets: [PeerAddress: [UInt8]] = [:]

    public init(_ target: [UInt8], from nodes: [Node]) {
        self.target = target
        add(nodes)
    }

    private mutating func add(_ nodes: [Node]) {
        for node in nodes where !known.contains(node) { known.append(node) }
        known.sort { Node.isCloser($0.id, than: $1.id, to: target) }
        known = Array(known.prefix(32))
    }

    public mutating func next() -> [Node] {
        var next: [Node] = []
        // Only while someone close wasn't asked yet.
        for node in known.prefix(12) where !asked.contains(node.address) {
            guard waiting.count < Self.atOnce, asked.count < Self.most else { break }
            asked.insert(node.address)
            waiting.insert(node.address)
            next.append(node)
        }
        return next
    }

    public mutating func answered(_ address: PeerAddress, nodes: [Node], ticket: [UInt8]?) {
        waiting.remove(address)
        if let ticket, ticket.count <= 64 { tickets[address] = ticket }
        add(nodes)
    }
    public mutating func failed(_ address: PeerAddress) {
        waiting.remove(address)
        known.removeAll { $0.address == address }
    }

    public var isOver: Bool { waiting.isEmpty && !known.prefix(12).contains { !asked.contains($0.address) } }
}
