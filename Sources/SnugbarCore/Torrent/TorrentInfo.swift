import CryptoKit
import Foundation

/// The 20 bytes that name a torrent.
public struct InfoHash: Hashable, Codable, Sendable {
    public let bytes: [UInt8]

    public init?(_ bytes: [UInt8]) {
        guard bytes.count == 20 else { return nil }
        self.bytes = bytes
    }

    public init(of data: [UInt8]) { bytes = Array(Insecure.SHA1.hash(data: data)) }

    public init?(hex: String) {
        let digits = Array(hex.utf8)
        guard digits.count == 40 else { return nil }
        var bytes: [UInt8] = []
        for place in stride(from: 0, to: 40, by: 2) {
            let pair = String(decoding: digits[place...place + 1], as: UTF8.self)
            guard let byte = UInt8(pair, radix: 16) else { return nil }
            bytes.append(byte)
        }
        self.bytes = bytes
    }

    public init?(base32: String) {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)
        guard base32.utf8.count == 32 else { return nil }
        var bytes: [UInt8] = []
        var bits = 0
        var count = 0
        for letter in base32.uppercased().utf8 {
            guard let value = letters.firstIndex(of: letter) else { return nil }
            bits = (bits << 5 | value) & 0xFFFF
            count += 5
            if count >= 8 {
                count -= 8
                bytes.append(UInt8(bits >> count & 0xFF))
            }
        }
        self.init(bytes)
    }

    public var hex: String { bytes.map { String(format: "%02x", $0) }.joined() }
}

public struct TorrentFile: Codable, Equatable, Sendable {
    /// Below the chosen folder, already made safe.
    public let path: String
    public let size: Int
    /// Bytes before this file in the whole torrent.
    public let offset: Int
}

/// What a torrent consists of.
public struct TorrentInfo: Equatable, Sendable {
    public static let block = 16_384
    /// More is damaged or meant to do harm.
    static let largestPiece = 64 << 20
    static let mostPieces = 1_000_000
    static let mostFiles = 50_000

    public let hash: InfoHash
    public let name: String
    public let pieceLength: Int
    public let hashes: [UInt8]
    public let files: [TorrentFile]
    public let size: Int
    /// Such a torrent asks only its own trackers for others.
    public let isPrivate: Bool
    /// As it came, for others who ask for it.
    public let raw: [UInt8]

    public var pieces: Int { hashes.count / 20 }

    /// - Parameter raw: the part named "info".
    public init?(_ raw: [UInt8]) {
        guard let info = Bencode.parse(raw), let length = info["piece length"]?.int,
            (1024...Self.largestPiece).contains(length), let hashes = info["pieces"]?.bytes,
            hashes.count % 20 == 0, (1...Self.mostPieces).contains(hashes.count / 20),
            let title = (info["name.utf-8"] ?? info["name"])?.text
        else { return nil }
        let name = SafeName.part(title)
        var files: [TorrentFile] = []
        var offset = 0
        if let list = info["files"]?.list {
            guard list.count <= Self.mostFiles else { return nil }
            var used: Set<String> = []
            for file in list {
                guard let size = file["length"]?.int, size >= 0,
                    let parts = (file["path.utf-8"] ?? file["path"])?.list, !parts.isEmpty, parts.count < 32
                else { return nil }
                let names = parts.compactMap(\.text).map(SafeName.part)
                let (next, tooLarge) = offset.addingReportingOverflow(size)
                guard names.count == parts.count, !tooLarge else { return nil }
                // Files that only fill up a piece hold nothing.
                let isPadding = file["attr"]?.text?.contains("p") == true
                if !isPadding {
                    let path = SafeName.free(([name] + names).joined(separator: "/"), used: &used)
                    files.append(TorrentFile(path: path, size: size, offset: offset))
                }
                offset = next
            }
        } else {
            guard let size = info["length"]?.int, size >= 0 else { return nil }
            files = [TorrentFile(path: name, size: size, offset: 0)]
            offset = size
        }
        guard !files.isEmpty, offset > 0, (offset - 1) / length + 1 == hashes.count / 20 else { return nil }
        hash = InfoHash(of: raw)
        self.name = name
        pieceLength = length
        self.hashes = hashes
        self.files = files
        size = offset
        isPrivate = info["private"]?.int == 1
        self.raw = raw
    }

    public func length(of piece: Int) -> Int {
        piece == pieces - 1 ? size - piece * pieceLength : pieceLength
    }

    public func isRight(_ data: [UInt8], piece: Int) -> Bool {
        guard piece >= 0, piece < pieces, data.count == length(of: piece) else { return false }
        return Array(Insecure.SHA1.hash(data: data)) == Array(hashes[piece * 20..<piece * 20 + 20])
    }

    public func pieces(of file: TorrentFile) -> Range<Int> {
        guard file.size > 0 else { return 0..<0 }
        return file.offset / pieceLength..<(file.offset + file.size - 1) / pieceLength + 1
    }

    /// Which parts of which files these bytes are.
    public func parts(offset: Int, count: Int) -> [(file: Int, offset: Int, range: Range<Int>)] {
        var low = 0
        var high = files.count
        while low < high {
            let middle = (low + high) / 2
            if files[middle].offset + files[middle].size <= offset { low = middle + 1 } else { high = middle }
        }
        var parts: [(file: Int, offset: Int, range: Range<Int>)] = []
        while low < files.count, files[low].offset < offset + count {
            let file = files[low]
            let start = max(offset, file.offset)
            let end = min(offset + count, file.offset + file.size)
            if start < end { parts.append((low, start - file.offset, start - offset..<end - offset)) }
            low += 1
        }
        return parts
    }
}

/// Names from strangers never lead out of the folder that the user chose, and never hide.
public enum SafeName {
    static let longest = 200

    public static func part(_ name: String) -> String {
        var clean = String(
            String.UnicodeScalarView(
                name.precomposedStringWithCanonicalMapping.unicodeScalars.map { scalar in
                    // Direction marks can make "exe.txt" out of "txt.exe".
                    scalar == "/" || scalar == ":" || CharacterSet.controlCharacters.contains(scalar)
                        || (0x202A...0x202E).contains(scalar.value)
                        || (0x2066...0x2069).contains(scalar.value)
                        ? "_" : scalar
                }))
        while clean.hasPrefix(".") { clean = "_" + clean.dropFirst() }
        clean = clean.trimmingCharacters(in: .whitespaces)
        if clean.utf8.count > longest {
            let ending = (clean as NSString).pathExtension
            let short = ending.utf8.count < 12 && !ending.isEmpty ? "." + ending : ""
            while clean.utf8.count > longest - short.utf8.count { clean.removeLast() }
            clean += short
        }
        return clean.isEmpty ? "_" : clean
    }

    /// Two files that would have the same name on this Mac get different ones.
    static func free(_ path: String, used: inout Set<String>) -> String {
        var next = path
        var number = 2
        while !used.insert(next.lowercased()).inserted {
            let base = (path as NSString).deletingPathExtension
            let ending = (path as NSString).pathExtension
            next = "\(base) \(number)" + (ending.isEmpty ? "" : "." + ending)
            number += 1
        }
        return next
    }
}

/// Where a torrent comes from: a file or a magnet link.
public struct TorrentSource: Codable, Equatable, Sendable {
    static let largestFile = 20 << 20
    static let mostTrackers = 40

    public var hash: InfoHash
    public var name: String
    /// Nil for a magnet link, until others sent it.
    public var info: [UInt8]?
    /// Groups. One of each is enough.
    public var trackers: [[String]]

    public init?(file: [UInt8]) {
        guard file.count <= Self.largestFile, let raw = Bencode.raw("info", in: file),
            let info = TorrentInfo(raw), let all = Bencode.parse(file)
        else { return nil }
        hash = info.hash
        name = info.name
        self.info = raw
        let groups =
            (all["announce-list"]?.list ?? []).compactMap { $0.list?.compactMap(\.text) }
        trackers = Self.usable(groups.isEmpty ? [[all["announce"]?.text].compactMap(\.self)] : groups)
    }

    public init?(magnet: String) {
        guard let parts = URLComponents(string: magnet.trimmingCharacters(in: .whitespacesAndNewlines)),
            parts.scheme?.lowercased() == "magnet"
        else { return nil }
        let items = parts.queryItems ?? []
        let marks = items.filter { $0.name == "xt" || $0.name.hasPrefix("xt.") }.compactMap(\.value)
        let prefix = "urn:btih:"
        guard
            let hash = marks.lazy.filter({ $0.lowercased().hasPrefix(prefix) })
                .map({ String($0.dropFirst(prefix.count)) })
                .compactMap({ InfoHash(hex: $0) ?? InfoHash(base32: $0) }).first
        else { return nil }
        self.hash = hash
        let title = items.first { $0.name == "dn" }?.value?.replacingOccurrences(of: "+", with: " ")
        name = title.map(SafeName.part) ?? hash.hex
        info = nil
        trackers = Self.usable(
            items.filter { $0.name == "tr" || $0.name.hasPrefix("tr.") }.compactMap(\.value).map { [$0] })
    }

    private static func usable(_ groups: [[String]]) -> [[String]] {
        var left = mostTrackers
        return groups.compactMap { group in
            let good = group.filter {
                guard let url = URL(string: $0), url.host()?.isEmpty == false else { return false }
                return ["http", "https", "udp"].contains(url.scheme?.lowercased())
            }.prefix(left)
            left -= good.count
            return good.isEmpty ? nil : Array(good)
        }
    }

    public var magnet: String {
        var parts = URLComponents()
        parts.scheme = "magnet"
        parts.queryItems =
            [URLQueryItem(name: "dn", value: name)]
            + trackers.flatMap(\.self).map { URLQueryItem(name: "tr", value: $0) }
        let rest = parts.percentEncodedQuery ?? ""
        return "magnet:?xt=urn:btih:\(hash.hex)&\(rest.replacingOccurrences(of: "+", with: "%2B"))"
    }
}
