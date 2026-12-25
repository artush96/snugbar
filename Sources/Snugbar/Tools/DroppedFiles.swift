import AppKit
import SnugbarCore

/// Files that the user drops on a folder of the Dock. As in Finder they are moved on the same disk and copied from another
/// one. Never replaces a file, and never removes one.
struct DroppedFiles: Equatable, Sendable {
    enum Verb: Sendable { case move, copy }
    /// To put it back later.
    struct Moved: Equatable, Sendable {
        let from: String
        let to: String
        let identity: String
    }
    struct Result: Sendable {
        var moved: [Moved] = []
        var failed = 0
        /// macOS, not the disk, said no to at least one.
        var isRefused = false
    }

    let verb: Verb
    let files: [String]
    /// Without links.
    let folder: String

    /// - Parameters:
    ///   - offers: what the app they come from allows, less what the user excludes with a key. Holding Option leaves only a copy.
    /// - Returns: nil when nothing should happen.
    init?(_ urls: [URL], to folder: String, offers: NSDragOperation, paths: SafePaths) {
        var target = stat()
        guard let folder = Files.realPath(folder), stat(folder, &target) == 0,
            target.st_mode & S_IFMT == S_IFDIR
        else { return nil }
        var files: [String] = []
        var canMove = offers.contains(.move) || offers == .generic
        for url in urls {
            // A link is moved itself, not what it points to.
            let plain = Files.plain(url) as NSString
            var info = stat()
            guard let parent = Files.realPath(plain.deletingLastPathComponent) else { return nil }
            let path = (parent as NSString).appendingPathComponent(plain.lastPathComponent)
            guard lstat(path, &info) == 0, !SafePaths.isInside(folder, path) else { return nil }
            let isAllowed = paths.allowsByHand(path)
            // The folders of macOS stay where they are, and a copy of all of Documents is no one's wish.
            if info.st_mode & S_IFMT == S_IFDIR, !isAllowed { return nil }
            if !isAllowed || info.st_dev != target.st_dev { canMove = false }
            files.append(path)
        }
        if canMove { files.removeAll { ($0 as NSString).deletingLastPathComponent == folder } }
        guard !files.isEmpty, canMove || offers.contains(.copy) else { return nil }
        verb = canMove ? .move : .copy
        self.files = files
        self.folder = folder
    }

    /// Off the main thread: a copy takes time, and macOS may ask the user first.
    func run() async -> Result {
        await Task.detached(priority: .userInitiated) { [self] in
            var result = Result()
            for file in files {
                let mark = FileMark(file)
                errno = 0
                if let place = verb == .move ? move(file) : copy(file) {
                    if verb == .move, let mark {
                        result.moved.append(Moved(from: file, to: place, identity: mark.identity))
                    }
                } else {
                    if [EPERM, EACCES].contains(errno) { result.isRefused = true }
                    result.failed += 1
                }
            }
            return result
        }.value
    }

    private func move(_ file: String) -> String? {
        Files.move(file, to: folder, name: (file as NSString).lastPathComponent, onAnyDisk: true)
    }

    /// First beside the folder, so a half copy is never seen in it. macOS clears that place if we end in the middle.
    private func copy(_ file: String) -> String? {
        let name = (file as NSString).lastPathComponent
        do {
            let work = try FileManager.default.url(
                for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: URL(filePath: folder),
                create: true)
            // Only our own copy, and only what is left of it.
            defer {
                let reason = errno
                try? FileManager.default.removeItem(at: work)
                errno = reason
            }
            let copy = Files.plain(work.appending(path: name))
            try FileManager.default.copyItem(atPath: file, toPath: copy)
            return Files.move(copy, to: folder, name: name, onAnyDisk: true)
        } catch {
            let codes: [CocoaError.Code] = [.fileWriteNoPermission, .fileReadNoPermission]
            errno = codes.contains { ($0.rawValue) == (error as NSError).code } ? EPERM : EIO
            return nil
        }
    }

    /// - Returns: false when something stayed, because it was changed or its old place is taken.
    static func putBack(_ moved: [Moved]) async -> Bool {
        await Task.detached(priority: .userInitiated) {
            var isDone = true
            for file in moved {
                let isSame = FileMark(file.to)?.identity == file.identity
                if !isSame || !Files.rename(file.to, to: file.from, onAnyDisk: true) { isDone = false }
            }
            return isDone
        }.value
    }
}
