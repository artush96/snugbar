import Darwin
import Foundation
import SnugbarCore

enum ArchiveFailure: Error, Equatable, Sendable {
    case notReadable
    case needsPassword(isWrong: Bool)
    /// Locked in a way that macOS can't open, such as a 7z file with a password.
    case lockNotSupported
    /// Names in an old encoding. The user has to choose one.
    case oddNames
    /// Bytes it would take.
    case tooLarge(Int64)
    case noRoom
    case notWritable
    case stopped
}

struct ArchiveContents: Equatable, Sendable {
    var entries: [ArchiveEntry]
    /// Bytes of the archive itself.
    var packed: Int64
    var hasOddNames: Bool { entries.contains(where: \.isOdd) }
    var size: Int64 { ArchiveRules.total(of: entries) }
}

/// Unpacks and packs with `bsdtar` of macOS. It runs as a process of its own: a damaged file can crash it, but not Snugbar.
@MainActor
final class ArchiveProgram {
    struct Request: Sendable {
        var file: URL
        /// The folder that gets the result.
        var folder: URL
        var encoding = NameEncoding.automatic
        var password = ""
        /// Nil for everything.
        var names: [String]?
        var alwaysMakesFolder = false
        /// The user agreed to a large result.
        var allowsLarge = false
    }

    struct Result: Equatable, Sendable {
        let place: URL
        /// False when a part of the archive was damaged or refused.
        let isComplete: Bool
    }

    static let argument = "--run-apart"
    private static let tar = "/usr/bin/bsdtar"
    private static let gzip = "/usr/bin/gzip"
    private static let prompt = Data("Enter passphrase".utf8)
    /// Longer lists only fill the memory.
    private static let longestList = 64_000_000
    /// Left free on the disk, so the Mac keeps working.
    private static let reserve: Int64 = 1_000_000_000
    nonisolated private static let quarantine = "com.apple.quarantine"

    private let program: URL?
    private let limit: @Sendable (Int64) -> Int64
    private var process: Process?
    private var reason: ArchiveFailure?

    /// - Parameters:
    ///   - program: Snugbar itself. It starts the tools without a terminal.
    ///   - limit: the largest quiet result for an archive of this size. Tests make it small.
    init(
        program: URL? = Bundle.main.executableURL,
        limit: @escaping @Sendable (Int64) -> Int64 = ArchiveRules.quietLimit
    ) {
        self.program = program
        self.limit = limit
    }

    /// The first moments of the process. Without a terminal, `bsdtar` reads the password from its input, where no other
    /// program sees it. In its arguments every program could.
    static func runAsProcess(_ arguments: [String]) -> Int32 {
        guard let tool = arguments.first, [tar, gzip].contains(tool) else { return EX_USAGE }
        if setsid() == -1 {
            let terminal = open("/dev/tty", O_RDWR)
            if terminal >= 0 {
                _ = ioctl(terminal, UInt(TIOCNOTTY))
                close(terminal)
            }
        }
        var words = arguments.map { strdup($0) } + [nil]
        execv(tool, &words)
        return EX_UNAVAILABLE
    }

    func stop() { end(.stopped) }

    private func end(_ reason: ArchiveFailure) {
        guard let process, self.reason == nil else { return }
        self.reason = reason
        process.terminate()
    }

    // MARK: Looking inside

    func list(_ file: URL, encoding: NameEncoding = .automatic) async throws(ArchiveFailure)
        -> ArchiveContents
    {
        let path = file.path(percentEncoded: false)
        guard let packed = Self.size(of: path) else { throw .notReadable }
        if ArchiveRules.isSqueezedFile(file.lastPathComponent) {
            let name = ArchiveRules.plainName(of: file.lastPathComponent)
            // Its real size is only known at the end.
            return ArchiveContents(
                entries: [ArchiveEntry(name: name, size: 0, isFolder: false)], packed: packed)
        }
        var output = Data()
        let status = try await run(
            Self.tar, Self.options(encoding) + ["--numeric-owner", "-tvf", path], input: "",
            onOutput: { [weak self] data in
                output.append(data)
                if output.count > Self.longestList { self?.end(.notReadable) }
            }, onError: { _ in })
        let entries = await Task.detached { [output] in
            output.split(separator: 0x0A).compactMap { ArchiveEntry(line: $0) }
        }.value
        guard !entries.isEmpty || status.isGood else {
            throw status.message.contains("encrypted") ? .lockNotSupported : .notReadable
        }
        return ArchiveContents(entries: entries, packed: packed)
    }

    // MARK: Unpacking

    /// Into a hidden folder first, which gets its name when everything is there. Stopping leaves nothing behind.
    /// - Parameter onEntry: how many names are done.
    func unpack(
        _ request: Request, onEntry: @escaping @MainActor (Int) -> Void = { _ in }
    ) async throws(ArchiveFailure) -> Result {
        let path = request.file.path(percentEncoded: false)
        guard let packed = Self.size(of: path) else { throw .notReadable }
        let folder = request.folder.path(percentEncoded: false)
        let work = (folder as NSString).appendingPathComponent(".snugbar-\(UUID().uuidString)")
        guard mkdir(work, 0o700) == 0 else { throw .notWritable }
        defer { Task.detached { Self.removeWork(work) } }
        let largest = request.allowsLarge ? Int64.max : limit(packed)
        let watch = Task { [weak self] in
            let start = Self.room(at: work)
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, !Task.isCancelled, let start, let free = Self.room(at: work) else { return }
                // Sizes in the list can be wrong on purpose, so the disk itself is watched.
                if free < Self.reserve { self.end(.noRoom) }
                if start - free > largest { self.end(.tooLarge(start - free)) }
            }
        }
        defer { watch.cancel() }
        let isGood =
            ArchiveRules.isSqueezedFile(request.file.lastPathComponent)
            ? try await unsqueeze(request.file, to: work, largest: largest)
            : try await unpackTar(request, to: work, onEntry: onEntry)
        let finished = await Task.detached {
            Self.finish(work, request: request, folder: folder)
        }.value
        guard let finished else { throw isGood ? .notWritable : .notReadable }
        return Result(place: URL(filePath: finished), isComplete: isGood)
    }

    private func unpackTar(
        _ request: Request, to work: String, onEntry: @escaping @MainActor (Int) -> Void
    ) async throws(ArchiveFailure) -> Bool {
        var arguments =
            Self.options(request.encoding) + [
                "-xvf", request.file.path(percentEncoded: false), "-C", work, "--no-same-owner",
            ]
        let names = FileManager.default.temporaryDirectory.appending(path: "snugbar-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: names) }
        if let chosen = request.names {
            let text = chosen.map { ArchiveRules.pattern(for: $0) + "\0" }.joined()
            guard (try? Files.writePrivately(Data(text.utf8), to: names, makesFolder: false)) != nil else {
                throw .notWritable
            }
            arguments += ["--null", "-T", names.path(percentEncoded: false)]
        }
        var questions = 0
        var done = 0
        var last = Data()
        let status = try await run(
            Self.tar, arguments, input: request.password + "\n", onOutput: { _ in },
            onError: { [weak self] data in
                done += data.count { $0 == 0x0A }
                onEntry(done)
                // A question can be cut in two pieces.
                let text = last + data
                var rest = text[...]
                while let found = rest.firstRange(of: Self.prompt) {
                    questions += 1
                    rest = rest[found.upperBound...]
                }
                last = Data(rest.suffix(Self.prompt.count - 1))
                // It asks once, and again only when the answer was wrong.
                if questions > (request.password.isEmpty ? 0 : 1) {
                    self?.end(.needsPassword(isWrong: !request.password.isEmpty))
                }
            })
        if status.isGood { return true }
        if status.message.contains("incorrect passphrase") {
            throw .needsPassword(isWrong: !request.password.isEmpty)
        }
        if status.message.contains("encrypted") { throw .lockNotSupported }
        if status.message.contains("Illegal byte sequence") { throw .oddNames }
        // With a wrong password the check of the first file can succeed by accident. Then the contents are nonsense.
        if questions > 0 { throw .needsPassword(isWrong: true) }
        return false
    }

    private func unsqueeze(_ file: URL, to work: String, largest: Int64) async throws(ArchiveFailure) -> Bool
    {
        let target = work + "/" + ArchiveRules.plainName(of: file.lastPathComponent)
        guard FileManager.default.createFile(atPath: target, contents: nil),
            let handle = FileHandle(forWritingAtPath: target)
        else { throw .notWritable }
        defer { try? handle.close() }
        return try await run(
            Self.gzip, ["-dc", file.path(percentEncoded: false)], input: "", output: handle,
            onOutput: { _ in }, onError: { _ in }
        ).isGood
    }

    /// - Returns: where the result is, or nil when there is none.
    private nonisolated static func finish(_ work: String, request: Request, folder: String) -> String? {
        let names = Files.names(in: work)
        guard !names.isEmpty else { return nil }
        prepare(work, mark: mark(of: request.file.path(percentEncoded: false)))
        if names.count == 1, !request.alwaysMakesFolder {
            return Files.move(work + "/" + names[0], to: folder, name: names[0])
        }
        chmod(work, 0o755)
        return Files.move(
            work, to: folder, name: ArchiveRules.plainName(of: request.file.lastPathComponent))
    }

    // MARK: Packing

    /// - Parameter files: all in the same folder.
    func pack(
        _ files: [URL], asZip: Bool, onEntry: @escaping @MainActor (Int) -> Void = { _ in }
    ) async throws(ArchiveFailure) -> URL {
        guard let first = files.first else { throw .notReadable }
        let folder = first.deletingLastPathComponent().path(percentEncoded: false)
        let ending = asZip ? "zip" : "tar.gz"
        let id = UUID().uuidString
        let work = (folder as NSString).appendingPathComponent(".snugbar-\(id)")
        let names = FileManager.default.temporaryDirectory.appending(path: "snugbar-\(id)")
        defer {
            unlink(work)
            try? FileManager.default.removeItem(at: names)
        }
        // Read from a file, because a name such as "@list" means something else in the arguments.
        let text = files.map { $0.lastPathComponent + "\0" }.joined()
        guard (try? Files.writePrivately(Data(text.utf8), to: names, makesFolder: false)) != nil else {
            throw .notWritable
        }
        var done = 0
        // Without the hidden files of macOS, which confuse other systems.
        let status = try await run(
            Self.tar,
            (asZip ? ["--format", "zip"] : ["-z"]) + [
                "-cvf", work, "--no-mac-metadata", "--no-xattrs", "--exclude", ".DS_Store", "-C", folder,
                "--null", "-T", names.path(percentEncoded: false),
            ], input: "", onOutput: { _ in },
            onError: {
                done += $0.count { $0 == 0x0A }
                onEntry(done)
            })
        guard status.isGood else { throw access(folder, W_OK) == 0 ? .notReadable : .notWritable }
        let name = files.count == 1 ? first.lastPathComponent : (folder as NSString).lastPathComponent
        guard let place = Files.move(work, to: folder, name: "\(name).\(ending)", ending: ending) else {
            throw .notWritable
        }
        return URL(filePath: place)
    }

    // MARK: Inside

    private struct Status {
        let isGood: Bool
        /// The end of what it complained about.
        let message: String
    }

    private static func options(_ encoding: NameEncoding) -> [String] {
        encoding.charset.map { ["--options", "hdrcharset=\($0)"] } ?? []
    }

    private func run(
        _ tool: String, _ arguments: [String], input: String, output: FileHandle? = nil,
        onOutput: @escaping @MainActor (Data) -> Void, onError: @escaping @MainActor (Data) -> Void
    ) async throws(ArchiveFailure) -> Status {
        guard let program, process == nil else { throw .notReadable }
        let process = Process()
        let (words, complaints, answers) = (Pipe(), Pipe(), Pipe())
        process.executableURL = program
        process.arguments = [Self.argument, tool] + arguments
        process.environment = ["LC_ALL": "en_US.UTF-8", "PATH": "/usr/bin:/bin"]
        process.standardOutput = output ?? words
        process.standardError = complaints
        process.standardInput = answers
        process.qualityOfService = .userInitiated
        let end = ProcessEnd(of: process)
        reason = nil
        guard (try? process.run()) != nil else { throw .notReadable }
        self.process = process
        if output != nil { try? words.fileHandleForWriting.close() }
        // The program may be gone already. Then writing must not end Snugbar.
        _ = fcntl(answers.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try? answers.fileHandleForWriting.write(contentsOf: Data(input.utf8))
        try? answers.fileHandleForWriting.close()
        let printed = Task {
            guard output == nil else { return }
            for await data in Self.pieces(of: words.fileHandleForReading) { onOutput(data) }
        }
        var tail = Data()
        for await data in Self.pieces(of: complaints.fileHandleForReading) {
            tail = (tail + data).suffix(4000)
            onError(data)
        }
        await printed.value
        await end.wait()
        self.process = nil
        if let reason { throw reason }
        return Status(
            isGood: process.terminationReason == .exit && process.terminationStatus == 0,
            message: String(decoding: tail, as: UTF8.self))
    }

    private nonisolated static func pieces(of handle: FileHandle) -> AsyncStream<Data> {
        AsyncStream { continuation in
            handle.readabilityHandler = { handle in
                let data = handle.availableData
                guard data.isEmpty else {
                    continuation.yield(data)
                    return
                }
                handle.readabilityHandler = nil
                continuation.finish()
            }
        }
    }

    private nonisolated static func size(of path: String) -> Int64? {
        var info = stat()
        guard stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, access(path, R_OK) == 0 else {
            return nil
        }
        return Int64(info.st_size)
    }

    private nonisolated static func room(at path: String) -> Int64? {
        var disk = statfs()
        guard statfs(path, &disk) == 0 else { return nil }
        return Int64(disk.f_bavail) * Int64(disk.f_bsize)
    }

    /// The mark that makes macOS check an app from the internet at its first start.
    nonisolated static func mark(of path: String) -> Data? {
        let count = getxattr(path, quarantine, nil, 0, 0, 0)
        guard count > 0 else { return nil }
        var data = Data(count: count)
        let read = data.withUnsafeMutableBytes { getxattr(path, quarantine, $0.baseAddress, count, 0, 0) }
        return read == count ? data : nil
    }

    /// Gives everything the mark of its archive, which `bsdtar` doesn't, and makes folders the user can open and move.
    private nonisolated static func prepare(_ folder: String, mark: Data?) {
        walk(folder) { path, isFolder in
            var info = stat()
            guard lstat(path, &info) == 0 else { return }
            if isFolder, info.st_mode & S_IRWXU != S_IRWXU { chmod(path, info.st_mode & 0o7777 | S_IRWXU) }
            guard let mark else { return }
            func set() -> Bool {
                mark.withUnsafeBytes {
                    setxattr(path, quarantine, $0.baseAddress, mark.count, 0, XATTR_NOFOLLOW)
                } == 0
            }
            if !set(), info.st_mode & S_IFMT == S_IFREG {
                // A file that can't be written can't be marked either.
                chmod(path, info.st_mode & 0o7777 | S_IWUSR)
                _ = set()
                chmod(path, info.st_mode & 0o7777)
            }
        }
    }

    /// Only for the hidden folder made here.
    private nonisolated static func removeWork(_ folder: String) {
        guard FileMark(folder) != nil else { return }
        walk(folder) { path, isFolder in if isFolder { chmod(path, 0o700) } }
        try? FileManager.default.removeItem(atPath: folder)
    }

    /// Doesn't follow links. A folder comes before what is in it.
    private nonisolated static func walk(_ folder: String, _ visit: (String, _ isFolder: Bool) -> Void) {
        guard let start = strdup(folder) else { return }
        defer { free(start) }
        var starts: [UnsafeMutablePointer<CChar>?] = [start, nil]
        guard let walk = fts_open(&starts, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return }
        defer { fts_close(walk) }
        while let entry = fts_read(walk) {
            let kind = Int32(entry.pointee.fts_info)
            if kind != FTS_DP { visit(String(cString: entry.pointee.fts_path), kind == FTS_D) }
        }
    }
}
