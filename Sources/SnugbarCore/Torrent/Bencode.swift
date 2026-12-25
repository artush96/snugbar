import Foundation

/// The format of torrent files and messages. What comes in is from strangers, so nothing here may crash.
public indirect enum Bencode: Equatable, Sendable {
    case int(Int)
    case bytes([UInt8])
    case list([Bencode])
    case dict([String: Bencode])

    public static func text(_ value: String) -> Bencode { .bytes(Array(value.utf8)) }

    public var int: Int? { if case .int(let value) = self { value } else { nil } }
    public var bytes: [UInt8]? { if case .bytes(let value) = self { value } else { nil } }
    public var list: [Bencode]? { if case .list(let value) = self { value } else { nil } }
    public var dict: [String: Bencode]? { if case .dict(let value) = self { value } else { nil } }
    public var text: String? { bytes.map { String(decoding: $0, as: UTF8.self) } }
    public subscript(key: String) -> Bencode? { dict?[key] }

    /// - Returns: nil when it is damaged. `end` is where the value stopped: more may follow.
    public static func read(_ data: [UInt8]) -> (value: Bencode, end: Int)? {
        var reader = Reader(data: data)
        guard let value = reader.value(depth: 0) else { return nil }
        return (value, reader.place)
    }

    public static func parse(_ data: [UInt8]) -> Bencode? { read(data)?.value }

    /// The bytes of one value of the outer dictionary, exactly as they came.
    public static func raw(_ key: String, in data: [UInt8]) -> [UInt8]? {
        var reader = Reader(data: data)
        guard reader.take(UInt8(ascii: "d")) else { return nil }
        while !reader.take(UInt8(ascii: "e")) {
            guard let name = reader.string() else { return nil }
            let start = reader.place
            guard reader.value(depth: 1) != nil else { return nil }
            if name == Array(key.utf8) { return Array(data[start..<reader.place]) }
        }
        return nil
    }

    public var encoded: [UInt8] {
        var out: [UInt8] = []
        write(to: &out)
        return out
    }

    private func write(to out: inout [UInt8]) {
        switch self {
        case .int(let value): out += Array("i\(value)e".utf8)
        case .bytes(let value):
            out += Array("\(value.count):".utf8)
            out += value
        case .list(let values):
            out.append(UInt8(ascii: "l"))
            for value in values { value.write(to: &out) }
            out.append(UInt8(ascii: "e"))
        case .dict(let values):
            out.append(UInt8(ascii: "d"))
            for (key, value) in values.sorted(by: {
                Array($0.key.utf8).lexicographicallyPrecedes($1.key.utf8)
            }) {
                Bencode.text(key).write(to: &out)
                value.write(to: &out)
            }
            out.append(UInt8(ascii: "e"))
        }
    }

    private struct Reader {
        static let deepest = 32
        let data: [UInt8]
        var place = 0

        mutating func take(_ byte: UInt8) -> Bool {
            guard place < data.count, data[place] == byte else { return false }
            place += 1
            return true
        }

        mutating func number(until end: UInt8) -> Int? {
            let isNegative = take(UInt8(ascii: "-"))
            var value = 0
            var digits = 0
            while place < data.count, data[place] != end {
                let digit = Int(data[place]) - 48
                guard (0...9).contains(digit), digits < 18 else { return nil }
                value = value * 10 + digit
                digits += 1
                place += 1
            }
            guard digits > 0, take(end) else { return nil }
            return isNegative ? -value : value
        }

        mutating func string() -> [UInt8]? {
            guard let count = number(until: UInt8(ascii: ":")), count >= 0, count <= data.count - place
            else { return nil }
            defer { place += count }
            return Array(data[place..<place + count])
        }

        mutating func value(depth: Int) -> Bencode? {
            guard place < data.count, depth < Self.deepest else { return nil }
            switch data[place] {
            case UInt8(ascii: "i"):
                place += 1
                return number(until: UInt8(ascii: "e")).map(Bencode.int)
            case UInt8(ascii: "l"):
                place += 1
                var values: [Bencode] = []
                while !take(UInt8(ascii: "e")) {
                    guard let next = value(depth: depth + 1) else { return nil }
                    values.append(next)
                }
                return .list(values)
            case UInt8(ascii: "d"):
                place += 1
                var values: [String: Bencode] = [:]
                while !take(UInt8(ascii: "e")) {
                    guard let key = string(), let next = value(depth: depth + 1) else { return nil }
                    values[String(decoding: key, as: UTF8.self)] = next
                }
                return .dict(values)
            default: return string().map(Bencode.bytes)
            }
        }
    }
}
