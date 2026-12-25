import Foundation

/// One line of an archive's table of contents.
public struct ArchiveEntry: Equatable, Sendable {
    public let name: String
    public let size: Int64
    public let isFolder: Bool
    /// The name is written in an old encoding that has to be chosen.
    public let isOdd: Bool

    public init(name: String, size: Int64, isFolder: Bool, isOdd: Bool = false) {
        self.name = name
        self.size = size
        self.isFolder = isFolder
        self.isOdd = isOdd
    }

    /// Reads a line of `bsdtar --numeric-owner -tv`: rights, links, two owners, size, three words of a date, name.
    /// Bytes and not text: names can be in any encoding.
    public init?(line: some Collection<UInt8>) {
        var rest = Array(line)[...]
        var fields: [ArraySlice<UInt8>] = []
        for _ in 0..<8 {
            rest = rest.drop { $0 == 0x20 }
            let field = rest.prefix { $0 != 0x20 }
            guard !field.isEmpty else { return nil }
            fields.append(field)
            rest = rest.dropFirst(field.count)
        }
        guard rest.first == 0x20, let kind = fields[0].first else { return nil }
        var name = Self.plain(rest.dropFirst())
        if kind == UInt8(ascii: "l"), let arrow = name.firstRange(of: Array(" -> ".utf8)) {
            name.removeSubrange(arrow.lowerBound...)
        }
        guard !name.isEmpty else { return nil }
        let text = String(bytes: name, encoding: .utf8)
        self.init(
            name: text ?? String(decoding: name, as: UTF8.self),
            size: max(Int64(String(decoding: fields[4], as: UTF8.self)) ?? 0, 0),
            isFolder: kind == UInt8(ascii: "d"), isOdd: text == nil)
    }

    /// The program writes bytes that it can't show as `\217`.
    private static func plain(_ bytes: ArraySlice<UInt8>) -> [UInt8] {
        var result: [UInt8] = []
        var index = bytes.startIndex
        while index < bytes.endIndex {
            defer { index += 1 }
            guard bytes[index] == UInt8(ascii: "\\"), index + 1 < bytes.endIndex else {
                result.append(bytes[index])
                continue
            }
            let digits = bytes[(index + 1)...].prefix(3)
            if digits.count == 3, let byte = UInt8(String(decoding: digits, as: UTF8.self), radix: 8) {
                result.append(byte)
                index += 3
            } else {
                let next = bytes[index + 1]
                result.append(next == UInt8(ascii: "n") ? 0x0A : next)
                index += 1
            }
        }
        return result
    }
}

/// How names in an old zip file are written. New ones say so themselves.
public enum NameEncoding: String, Codable, CaseIterable, Sendable {
    case automatic, cyrillicDOS, cyrillicWindows, western, japanese, chinese, korean

    /// The name that `bsdtar` knows it by.
    public var charset: String? {
        switch self {
        case .automatic: nil
        case .cyrillicDOS: "CP866"
        case .cyrillicWindows: "CP1251"
        case .western: "CP850"
        case .japanese: "CP932"
        case .chinese: "CP936"
        case .korean: "CP949"
        }
    }
}

/// Kinds of archives that can open with Snugbar by a double-click.
public enum ArchiveType: String, Codable, CaseIterable, Sendable {
    case zip, sevenZip, rar, tar, other

    /// What macOS calls them.
    public var identifiers: [String] {
        switch self {
        case .zip: ["public.zip-archive"]
        case .sevenZip: ["org.7-zip.7-zip-archive"]
        case .rar: ["com.rarlab.rar-archive"]
        case .tar:
            [
                "public.tar-archive", "org.gnu.gnu-zip-tar-archive", "org.gnu.gnu-zip-archive",
                "public.tar-bzip2-archive", "public.bzip2-archive", "org.tukaani.xz-archive",
                "org.tukaani.tar-xz-archive",
            ]
        case .other:
            ["public.cpio-archive", "com.apple.xar-archive", "cx.c3.lha-archive", "com.microsoft.cab"]
        }
    }
}

public enum ArchiveRules {
    /// One file made smaller, without a list of names inside.
    static let squeezed = ["gz", "bz2", "xz", "z"]
    static let tars = squeezed.map { "tar." + $0 } + ["tgz", "tbz", "tbz2", "txz", "tar"]
    static let others = [
        "zip", "7z", "rar", "cab", "iso", "xar", "pkg", "cpio", "lha", "lzh", "ar", "deb", "jar", "cbz",
        "cbr", "warc",
    ]

    /// By name only.
    public static func isArchive(_ name: String) -> Bool { ending(of: name) != nil }

    public static func isSqueezedFile(_ name: String) -> Bool {
        ending(of: name).map(squeezed.contains) ?? false
    }

    private static func ending(of name: String) -> String? {
        let name = name.lowercased()
        return (tars + others + squeezed).first { name.hasSuffix("." + $0) && name.count > $0.count + 1 }
    }

    /// `photos.tar.gz` becomes `photos`.
    public static func plainName(of name: String) -> String {
        guard let ending = ending(of: name) else { return name }
        return String(name.dropLast(ending.count + 1))
    }

    /// An archive that grows this much is probably made to fill the disk.
    static let suspiciousSize: Int64 = 5_000_000_000
    static let suspiciousGrowth: Int64 = 10

    /// The largest result that is unpacked without asking.
    public static func quietLimit(packed: Int64) -> Int64 {
        max(suspiciousSize, packed.multipliedReportingOverflow(by: suspiciousGrowth).partialValue)
    }

    public static func total(of entries: [ArchiveEntry]) -> Int64 {
        entries.reduce(0) { sum, entry in
            let (total, isTooLarge) = sum.addingReportingOverflow(entry.size)
            return isTooLarge ? .max : total
        }
    }

    /// The program reads names to unpack as patterns.
    public static func pattern(for name: String) -> String {
        name.reduce(into: "") { result, letter in
            if "\\*?[]".contains(letter) { result.append("\\") }
            result.append(letter)
        }
    }
}

public enum FreeName {
    /// The first of `Photo.jpg`, `Photo 2.jpg`, `Photo 3.jpg` that isn't taken.
    public static func find(_ name: String, isTaken: (String) -> Bool) -> String {
        guard isTaken(name) else { return name }
        let ending = (name as NSString).pathExtension
        let start = ending.isEmpty ? name : (name as NSString).deletingPathExtension
        var number = 2
        while true {
            let next = "\(start) \(number)" + (ending.isEmpty ? "" : ".\(ending)")
            if !isTaken(next) { return next }
            number += 1
        }
    }
}
