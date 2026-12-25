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

    /// Stays the same when the file is moved on its disk or gets another name.
    var identity: String { "\(device)-\(number)" }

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

@_silgen_name("fsgetpath")
private func pathOfFile(
    _ buffer: UnsafeMutablePointer<CChar>, _ size: Int, _ volume: UnsafeMutablePointer<fsid_t>,
    _ number: UInt64
) -> Int

/// A file by its number, which stays the same when it is moved on its disk.
struct FilePlace: Sendable {
    private let volume: fsid_t
    private let number: UInt64

    init?(_ path: String) {
        var info = stat()
        var disk = statfs()
        guard lstat(path, &info) == 0, statfs(path, &disk) == 0 else { return nil }
        volume = disk.f_fsid
        number = info.st_ino
    }

    /// Where it is now, or nil when it is gone. Needs no permission, also not for the Trash.
    var path: String? {
        var volume = volume
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard pathOfFile(&buffer, buffer.count, &volume, number) > 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

enum Files {
    static func isInTrash(_ path: String) -> Bool { path.contains("/.Trash/") || path.contains("/.Trashes/") }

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

    /// Moves a file on its disk under the first free name. Never replaces anything.
    /// - Parameters:
    ///   - ending: stays at the end when a number is added. Nil takes it from the name.
    ///   - onAnyDisk: see `rename`.
    /// - Returns: where it is now, or nil when it stayed.
    static func move(
        _ path: String, to folder: String, name: String, ending: String? = nil, onAnyDisk: Bool = false
    ) -> String? {
        for _ in 0..<100 {
            var free = FreeName.find(ending.map { String(name.dropLast($0.count + 1)) } ?? name) {
                FileMark(folder + "/" + $0 + (ending.map { "." + $0 } ?? "")) != nil
            }
            if let ending { free += "." + ending }
            let target = (folder as NSString).appendingPathComponent(free)
            if rename(path, to: target, onAnyDisk: onAnyDisk) { return target }
            // Another program can take the name at the same moment.
            guard errno == EEXIST else { return nil }
        }
        return nil
    }

    /// Never replaces anything.
    /// - Parameter onAnyDisk: some disks, such as exFAT, can't promise that in one step. Then it looks first. Only for what
    ///   the user does by hand.
    static func rename(_ path: String, to target: String, onAnyDisk: Bool) -> Bool {
        if renamex_np(path, target, UInt32(RENAME_EXCL)) == 0 { return true }
        guard onAnyDisk, errno == ENOTSUP else { return false }
        guard FileMark(target) == nil else {
            errno = EEXIST
            return false
        }
        return Darwin.rename(path, target) == 0
    }

    /// Only for the user's own account.
    static func writePrivately(_ data: Data, to file: URL, makesFolder: Bool = true) throws {
        let manager = FileManager.default
        if makesFolder {
            try manager.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
        }
        try data.write(to: file, options: .atomic)
        try manager.setAttributes(
            [.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
    }
}
