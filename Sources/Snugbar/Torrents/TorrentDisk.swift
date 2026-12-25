import Darwin
import Foundation
import SnugbarCore

/// Reads and writes the files of one torrent, away from the main thread.
final class TorrentDisk: @unchecked Sendable {
    private static let mostOpen = 24

    let info: TorrentInfo
    let folder: String
    /// Another name than that of the torrent when something else had it already.
    let root: String
    private let queue: DispatchQueue
    /// Only used on the queue.
    private var open: [Int: Int32] = [:]
    private var order: [Int] = []

    init(_ info: TorrentInfo, folder: String, root: String) {
        self.info = info
        self.folder = folder
        self.root = root
        queue = DispatchQueue(label: "torrent.disk", qos: .utility)
    }

    deinit { for handle in open.values { Darwin.close(handle) } }

    func path(of file: Int) -> String {
        let path = info.files[file].path
        return folder + "/" + root + path.dropFirst(info.name.count)
    }

    /// Something of that name that isn't ours is never written to.
    static func freeRoot(_ info: TorrentInfo, in folder: String) -> String {
        FreeName.find(info.name) { FileMark(folder + "/" + $0) != nil }
    }

    private func on<Result: Sendable>(_ work: @escaping @Sendable () -> Result) async -> Result {
        await withCheckedContinuation { done in queue.async { done.resume(returning: work()) } }
    }

    private func handle(_ file: Int, creates: Bool) -> Result<Int32, TorrentFailure> {
        if let known = open[file] { return .success(known) }
        let path = path(of: file)
        var handle = Darwin.open(path, O_RDWR | O_NOFOLLOW | O_CLOEXEC)
        if handle < 0, errno == ENOENT, creates {
            let parent = (path as NSString).deletingLastPathComponent
            try? FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
            handle = Darwin.open(path, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
            // As a browser does it: macOS checks a program from the internet before it opens the first time.
            let mark = "0083;\(String(Int(Date.now.timeIntervalSince1970), radix: 16));Snugbar;"
            if handle >= 0 { fsetxattr(handle, "com.apple.quarantine", mark, mark.utf8.count, 0, 0) }
        }
        // Only to share it.
        if handle < 0, errno == EACCES, !creates {
            handle = Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        }
        guard handle >= 0 else {
            return .failure(errno == ENOSPC ? .noRoom : creates ? .notWritable : .filesMissing)
        }
        if order.count >= Self.mostOpen, let oldest = order.first {
            order.removeFirst()
            if let old = open.removeValue(forKey: oldest) { Darwin.close(old) }
        }
        open[file] = handle
        order.append(file)
        return .success(handle)
    }

    /// - Returns: nil when everything is written.
    func write(_ data: [UInt8], piece: Int) async -> TorrentFailure? {
        await on { [self] in
            for part in info.parts(offset: piece * info.pieceLength, count: data.count) {
                switch handle(part.file, creates: true) {
                case .failure(let failure): return failure
                case .success(let handle):
                    var place = part.range.lowerBound
                    var offset = part.offset
                    while place < part.range.upperBound {
                        let count = data.withUnsafeBytes {
                            pwrite(
                                handle, $0.baseAddress! + place, part.range.upperBound - place, off_t(offset))
                        }
                        if count < 0, errno == EINTR { continue }
                        guard count > 0 else {
                            return errno == ENOSPC || errno == EDQUOT ? .noRoom : .notWritable
                        }
                        place += count
                        offset += count
                    }
                }
            }
            return nil
        }
    }

    func read(offset: Int, count: Int) async -> [UInt8]? {
        await on { [self] in readNow(offset: offset, count: count) }
    }

    private func readNow(offset: Int, count: Int) -> [UInt8]? {
        var data = [UInt8](repeating: 0, count: count)
        for part in info.parts(offset: offset, count: count) {
            guard case .success(let handle) = handle(part.file, creates: false) else { return nil }
            var place = part.range.lowerBound
            var offset = part.offset
            while place < part.range.upperBound {
                let end = part.range.upperBound
                let count = data.withUnsafeMutableBytes {
                    pread(handle, $0.baseAddress! + place, end - place, off_t(offset))
                }
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return nil }
                place += count
                offset += count
            }
        }
        return data
    }

    /// Reads one whole piece and compares it.
    func isRight(_ piece: Int) async -> Bool {
        await on { [self] in
            readNow(offset: piece * info.pieceLength, count: info.length(of: piece))
                .map { info.isRight($0, piece: piece) } ?? false
        }
    }

    /// Files without content belong to it, too.
    func makeEmptyFiles() async {
        await on { [self] in
            for (number, file) in info.files.enumerated() where file.size == 0 {
                _ = handle(number, creates: true)
            }
        }
    }

    /// Whether the files with something in them are still there.
    func hasFiles(_ numbers: [Int]) async -> Bool {
        await on { [self] in numbers.allSatisfy { FileMark(path(of: $0)) != nil } }
    }

    func close() {
        queue.async { [self] in
            for handle in open.values { Darwin.close(handle) }
            open = [:]
            order = []
        }
    }
}
