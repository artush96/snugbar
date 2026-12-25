import Foundation

/// Asks a tracker who else shares a torrent.
public struct TrackerRequest: Sendable {
    public enum Event: String, Sendable {
        case none = ""
        case started, stopped, completed
    }

    public var hash: InfoHash
    public var id: [UInt8]
    public var port: Int
    public var uploaded: Int
    public var downloaded: Int
    public var left: Int
    public var event: Event
    public var key: Int

    public init(
        hash: InfoHash, id: [UInt8], port: Int, uploaded: Int, downloaded: Int, left: Int, event: Event,
        key: Int
    ) {
        self.hash = hash
        self.id = id
        self.port = port
        self.uploaded = uploaded
        self.downloaded = downloaded
        self.left = left
        self.event = event
        self.key = key
    }

    static func escaped(_ bytes: [UInt8]) -> String {
        bytes.map { byte in
            let isPlain =
                switch byte {
                case 48...57, 65...90, 97...122, 45, 46, 95, 126: true
                default: false
                }
            return isPlain ? String(UnicodeScalar(byte)) : String(format: "%%%02X", byte)
        }.joined()
    }

    /// What is added to the address of an HTTP tracker.
    public var query: String {
        var parts = [
            "info_hash=\(Self.escaped(hash.bytes))", "peer_id=\(Self.escaped(id))", "port=\(port)",
            "uploaded=\(uploaded)", "downloaded=\(downloaded)", "left=\(left)", "compact=1",
            "numwant=\(event == .stopped ? 0 : 80)", "key=\(String(key, radix: 16))",
        ]
        if event != .none { parts.append("event=\(event.rawValue)") }
        return parts.joined(separator: "&")
    }

    // MARK: UDP

    private static let magic = [UInt8].number(0x417_2710_1980, count: 8)

    public static func connect(_ number: Int) -> [UInt8] {
        magic + .number(0, count: 4) + .number(number, count: 4)
    }

    /// - Returns: the ticket for the real question.
    public static func ticket(_ data: [UInt8], for number: Int) -> [UInt8]? {
        guard data.count >= 16, data.number(at: 0, count: 4) == 0, data.number(at: 4, count: 4) == number
        else { return nil }
        return Array(data[8..<16])
    }

    public func announce(_ ticket: [UInt8], _ number: Int) -> [UInt8] {
        let events: [Event] = [.none, .completed, .started, .stopped]
        var data = ticket + .number(1, count: 4) + .number(number, count: 4) + hash.bytes + id
        data += .number(downloaded, count: 8) + .number(left, count: 8) + .number(uploaded, count: 8)
        data += .number(events.firstIndex(of: event) ?? 0, count: 4) + .number(0, count: 4)
        data +=
            .number(key, count: 4) + .number(event == .stopped ? 0 : 80, count: 4) + .number(port, count: 2)
        return data
    }
}

public struct TrackerAnswer: Equatable, Sendable {
    public var peers: [PeerAddress] = []
    /// Seconds until the next question.
    public var interval = 1800
    public var seeds: Int?
    public var loaders: Int?
    /// What the tracker says is wrong.
    public var failure: String?

    private static func between(_ value: Int?) -> Int { min(max(value ?? 1800, 60), 7200) }

    public init(failure: String) { self.failure = failure }

    public init?(http body: [UInt8]) {
        guard let all = Bencode.parse(body)?.dict else { return nil }
        if let reason = all["failure reason"]?.text {
            failure = String(reason.prefix(120))
            return
        }
        interval = Self.between(all["interval"]?.int)
        seeds = all["complete"]?.int
        loaders = all["incomplete"]?.int
        if let short = all["peers"]?.bytes {
            peers = PeerAddress.list(short)
        } else if let list = all["peers"]?.list {
            // Written out. Only plain addresses: a name could lead to a device at home.
            peers = list.compactMap { item in
                guard let host = item["ip"]?.text, let port = item["port"]?.int else { return nil }
                return PeerAddress(host: host, port: port)?.compact.flatMap { PeerAddress.list($0).first }
            }
        }
        peers += PeerAddress.list(all["peers6"]?.bytes ?? [], isIPv6: true)
    }

    public init?(udp data: [UInt8], for number: Int) {
        guard data.number(at: 4, count: 4) == number, let action = data.number(at: 0, count: 4) else {
            return nil
        }
        if action == 3 {
            failure = String(String(decoding: data.dropFirst(8), as: UTF8.self).prefix(120))
            return
        }
        guard action == 1, data.count >= 20 else { return nil }
        interval = Self.between(data.number(at: 8, count: 4))
        loaders = data.number(at: 12, count: 4)
        seeds = data.number(at: 16, count: 4)
        let rest = Array(data.dropFirst(20))
        peers = PeerAddress.list(Array(rest.prefix(rest.count / 6 * 6)))
    }
}

/// Cuts the answer of a web server into its parts.
public struct HTTPAnswer: Equatable, Sendable {
    public static let largest = 2 << 20
    public let status: Int
    public let location: String?
    public let body: [UInt8]

    /// - Parameter isClosed: nothing more will come.
    /// - Returns: nil while a part is missing or when it is damaged.
    public init?(_ data: [UInt8], isClosed: Bool) {
        let line = Array("\r\n\r\n".utf8)
        guard data.count >= 16,
            let split = (0...min(data.count - 4, 32_768)).first(where: { Array(data[$0..<$0 + 4]) == line })
        else { return nil }
        let lines = String(decoding: data[..<split], as: UTF8.self).components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ")
        guard first.count >= 2, first[0].hasPrefix("HTTP/"), let status = Int(first[1]) else { return nil }
        var fields: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            fields[line[..<colon].lowercased()] =
                line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let rest = Array(data[(split + 4)...])
        self.status = status
        location = fields["location"]
        if fields["transfer-encoding"]?.lowercased().contains("chunked") == true {
            guard let whole = Self.joined(rest) else { return nil }
            body = whole
        } else if let count = fields["content-length"].flatMap(Int.init), count >= 0 {
            guard rest.count >= count else { return nil }
            body = Array(rest.prefix(count))
        } else {
            guard isClosed else { return nil }
            body = rest
        }
    }

    private static func joined(_ data: [UInt8]) -> [UInt8]? {
        var whole: [UInt8] = []
        var place = 0
        while true {
            guard let end = data[place...].firstIndex(of: 13), end + 2 <= data.count,
                let size = Int(
                    String(decoding: data[place..<end], as: UTF8.self).prefix { $0 != ";" }
                        .trimmingCharacters(in: .whitespaces), radix: 16), size >= 0, size <= largest
            else { return nil }
            place = end + 2
            if size == 0 { return whole }
            guard data.count - place >= size + 2 else { return nil }
            whole += data[place..<place + size]
            place += size + 2
        }
    }
}
