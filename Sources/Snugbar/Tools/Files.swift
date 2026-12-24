import Foundation
import SnugbarCore

/// A file as it was when we looked at it, so another one that took its place is noticed.
struct FileMark: Codable, Equatable, Sendable {
    let path: String
    private let device: Int32
    private let number: UInt64
    private let isFolder: Bool
    /// Nil for a folder: working apps change what is inside all the time.
    private let changed: Date?

    /// - Returns: nil when there is nothing. A link counts as itself, not as what it points to.
    init?(_ path: String) {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        self.path = path
        device = info.st_dev
        number = info.st_ino
        isFolder = info.st_mode & S_IFMT == S_IFDIR
        let time = info.st_mtimespec
        changed =
            isFolder ? nil : Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1e9)
    }
}

enum Files {
    /// Without links, as macOS spells it.
    static func realPath(_ path: String) -> String? {
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }

    static var home: String {
        let home = URL.homeDirectory.path(percentEncoded: false)
        return realPath(home) ?? home
    }

    /// Names in a folder, or none when it can't be read.
    static func names(in folder: String) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
    }

    /// The space that a file or folder takes on the disk. Doesn't follow links, leave the disk or load cloud files.
    static func size(_ path: String) -> Int64 {
        guard let start = strdup(path) else { return 0 }
        defer { free(start) }
        var starts: [UnsafeMutablePointer<CChar>?] = [start, nil]
        guard let walk = fts_open(&starts, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return 0 }
        defer { fts_close(walk) }
        var total: Int64 = 0
        while let entry = fts_read(walk) {
            if Task.isCancelled { break }
            guard let info = entry.pointee.fts_statp else { continue }
            switch Int32(entry.pointee.fts_info) {
            case FTS_D where info.pointee.st_flags & UInt32(SF_DATALESS) != 0:
                fts_set(walk, entry, FTS_SKIP)
            case FTS_F, FTS_SL, FTS_DEFAULT: total += Int64(info.pointee.st_blocks) * 512
            default: break
            }
        }
        return total
    }

    /// Whether the user gave Snugbar Full Disk Access. Opening this file asks nothing.
    static var hasFullAccess: Bool {
        let file = open(home + "/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
        guard file >= 0 else { return false }
        close(file)
        return true
    }

    static var freeSpace: Int64? {
        let values = try? URL.homeDirectory.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey
        ])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    /// Only for the user's own account.
    static func writePrivately(_ data: Data, to file: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try data.write(to: file, options: .atomic)
        try manager.setAttributes(
            [.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
    }
}
