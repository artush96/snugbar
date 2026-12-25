import Foundation

extension [UInt8] {
    /// Big-endian. Nil when there are too few bytes.
    func number(at place: Int, count: Int) -> Int? {
        guard place >= 0, count <= 8, place + count <= self.count else { return nil }
        return self[place..<place + count].reduce(0) { $0 << 8 | Int($1) }
    }

    static func number(_ value: Int, count: Int) -> [UInt8] {
        (0..<count).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
    }
}

public struct PeerHello: Equatable, Sendable {
    public static let length = 68
    private static let name = [19] + Array("BitTorrent protocol".utf8)

    public let hash: InfoHash
    public let id: [UInt8]
    public var hasExtensions = true
    public var hasDHT = false

    public init(hash: InfoHash, id: [UInt8], hasDHT: Bool = false) {
        self.hash = hash
        self.id = id
        self.hasDHT = hasDHT
    }

    public init?(_ data: [UInt8]) {
        guard data.count >= Self.length, Array(data[0..<20]) == Self.name,
            let hash = InfoHash(Array(data[28..<48]))
        else { return nil }
        self.hash = hash
        id = Array(data[48..<68])
        hasExtensions = data[25] & 0x10 != 0
        hasDHT = data[27] & 1 != 0
    }

    public var encoded: [UInt8] {
        Self.name + [0, 0, 0, 0, 0, hasExtensions ? 0x10 : 0, 0, hasDHT ? 1 : 0] + hash.bytes + id
    }
}

public struct BlockID: Hashable, Sendable {
    public let piece: Int
    public let offset: Int
    public let length: Int
    public init(piece: Int, offset: Int, length: Int) {
        self.piece = piece
        self.offset = offset
        self.length = length
    }
}

public enum PeerMessage: Equatable, Sendable {
    case keepAlive, choke, unchoke, interested, notInterested
    case have(Int)
    case bitfield([UInt8])
    case request(BlockID)
    case piece(Int, offset: Int, data: [UInt8])
    case cancel(BlockID)
    case port(Int)
    case extended(Int, [UInt8])
    /// From a newer program. It is left out.
    case unknown

    public var encoded: [UInt8] {
        func message(_ id: UInt8, _ body: [UInt8] = []) -> [UInt8] {
            .number(body.count + 1, count: 4) + [id] + body
        }
        func body(_ block: BlockID) -> [UInt8] {
            .number(block.piece, count: 4) + .number(block.offset, count: 4) + .number(block.length, count: 4)
        }
        return switch self {
        case .keepAlive, .unknown: [0, 0, 0, 0]
        case .choke: message(0)
        case .unchoke: message(1)
        case .interested: message(2)
        case .notInterested: message(3)
        case .have(let piece): message(4, .number(piece, count: 4))
        case .bitfield(let bits): message(5, bits)
        case .request(let block): message(6, body(block))
        case .piece(let piece, let offset, let data):
            message(7, .number(piece, count: 4) + .number(offset, count: 4) + data)
        case .cancel(let block): message(8, body(block))
        case .port(let port): message(9, .number(port, count: 2))
        case .extended(let id, let data): message(20, [UInt8(truncatingIfNeeded: id)] + data)
        }
    }

    fileprivate init?(id: UInt8, _ body: [UInt8]) {
        func block() -> BlockID? {
            guard body.count == 12, let piece = body.number(at: 0, count: 4),
                let offset = body.number(at: 4, count: 4), let length = body.number(at: 8, count: 4)
            else { return nil }
            return BlockID(piece: piece, offset: offset, length: length)
        }
        switch id {
        case 0: self = .choke
        case 1: self = .unchoke
        case 2: self = .interested
        case 3: self = .notInterested
        case 4:
            guard body.count == 4, let piece = body.number(at: 0, count: 4) else { return nil }
            self = .have(piece)
        case 5: self = .bitfield(body)
        case 6:
            guard let block = block() else { return nil }
            self = .request(block)
        case 7:
            guard let piece = body.number(at: 0, count: 4), let offset = body.number(at: 4, count: 4)
            else { return nil }
            self = .piece(piece, offset: offset, data: Array(body.dropFirst(8)))
        case 8:
            guard let block = block() else { return nil }
            self = .cancel(block)
        case 9:
            guard let port = body.number(at: 0, count: 2) else { return nil }
            self = .port(port)
        case 20:
            guard let first = body.first else { return nil }
            self = .extended(Int(first), Array(body.dropFirst()))
        default: self = .unknown
        }
    }
}

/// Cuts what arrives into messages.
public struct PeerInbox: Sendable {
    public enum Failure: Error { case damaged }
    /// The largest list of pieces. A block is much smaller.
    static let largest = 1 << 20

    private var data: [UInt8] = []
    private var place = 0
    public init() {}

    public mutating func add(_ bytes: [UInt8]) { data += bytes }

    public mutating func take(_ count: Int) -> [UInt8]? {
        guard data.count - place >= count else { return nil }
        defer {
            place += count
            // Moving the rest for each message would cost more than the messages.
            if place > 1 << 18 || place == data.count {
                data.removeFirst(place)
                place = 0
            }
        }
        return Array(data[place..<place + count])
    }

    /// - Returns: nil when the next one isn't complete yet.
    public mutating func next() throws -> PeerMessage? {
        guard let length = data.number(at: place, count: 4) else { return nil }
        guard length <= Self.largest else { throw Failure.damaged }
        guard data.count - place >= length + 4, let all = take(length + 4) else { return nil }
        guard length > 0 else { return .keepAlive }
        guard let message = PeerMessage(id: all[4], Array(all.dropFirst(5))) else { throw Failure.damaged }
        return message
    }
}

/// Which pieces someone has.
public struct PieceSet: Equatable, Sendable {
    public private(set) var bits: [Bool]
    public private(set) var count = 0

    public init(_ size: Int) { bits = Array(repeating: false, count: size) }

    /// - Returns: nil when it doesn't belong to a torrent of this size.
    public init?(_ size: Int, _ bytes: [UInt8]) {
        guard bytes.count == (size + 7) / 8 else { return nil }
        self.init(size)
        for place in 0..<bytes.count * 8 where bytes[place / 8] & 0x80 >> (place % 8) != 0 {
            guard place < size else { return nil }
            insert(place)
        }
    }

    public var bytes: [UInt8] {
        var bytes = [UInt8](repeating: 0, count: (bits.count + 7) / 8)
        for (place, isSet) in bits.enumerated() where isSet { bytes[place / 8] |= 0x80 >> (place % 8) }
        return bytes
    }

    public var isFull: Bool { count == bits.count }
    public func has(_ piece: Int) -> Bool { bits.indices.contains(piece) && bits[piece] }

    public mutating func insert(_ piece: Int) {
        guard bits.indices.contains(piece), !bits[piece] else { return }
        bits[piece] = true
        count += 1
    }

    public mutating func remove(_ piece: Int) {
        guard has(piece) else { return }
        bits[piece] = false
        count -= 1
    }
}

/// An address of someone who shares.
public struct PeerAddress: Hashable, Codable, Sendable {
    public let host: String
    public let port: Int

    public init?(host: String, port: Int) {
        guard (1...65_535).contains(port), !host.isEmpty else { return nil }
        self.host = host
        self.port = port
    }

    /// The short form: 4 or 16 bytes and the port.
    public static func list(_ data: [UInt8], isIPv6: Bool = false) -> [PeerAddress] {
        let size = isIPv6 ? 16 : 4
        guard data.count % (size + 2) == 0 else { return [] }
        return stride(from: 0, to: data.count, by: size + 2).compactMap { start in
            let bytes = Array(data[start..<start + size])
            guard isUsable(bytes), let port = data.number(at: start + size, count: 2) else { return nil }
            let host =
                isIPv6
                ? stride(from: 0, to: 16, by: 2)
                    .map { String(Int(bytes[$0]) << 8 | Int(bytes[$0 + 1]), radix: 16) }
                    .joined(separator: ":")
                : bytes.map(String.init).joined(separator: ".")
            return PeerAddress(host: host, port: port)
        }
    }

    /// Nobody can send Snugbar to this Mac or to the devices around it.
    public static func isUsable(_ bytes: [UInt8]) -> Bool {
        if bytes.count == 16 {
            let isMapped = bytes[0..<10].allSatisfy { $0 == 0 } && bytes[10] == 255 && bytes[11] == 255
            if isMapped { return isUsable(Array(bytes[12...])) }
            // Only addresses of the open internet.
            return bytes[0] & 0xE0 == 0x20
        }
        guard bytes.count == 4 else { return false }
        return switch (bytes[0], bytes[1]) {
        case (0, _), (10, _), (127, _), (224..., _), (169, 254), (192, 168): false
        case (172, 16...31), (100, 64...127): false
        default: true
        }
    }

    /// Nil for a name or an IPv6 address.
    public var compact: [UInt8]? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        return parts.count == 4 ? parts + .number(port, count: 2) : nil
    }
}
