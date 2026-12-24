import Foundation

/// The file of recorded keys. Each recording is added at the end, and only the user's account can read it.
@MainActor
final class KeyFile {
    enum Failure: Error, Equatable { case notWritable, notOurs, full }

    nonisolated static let name = "Snugbar keys.txt"
    /// The first line, so another file with this name is never written to or deleted.
    private nonisolated static let title = "Snugbar key recording\n"
    static let largest = 10_000_000

    private let handle: FileHandle
    private var size: Int
    private let largest: Int

    static func url(in folder: String) -> URL { URL(filePath: folder).appending(path: name) }

    init(folder: String, largest: Int = KeyFile.largest) throws(Failure) {
        self.largest = largest
        let path = Self.url(in: folder).path(percentEncoded: false)
        let file = open(path, O_RDWR | O_APPEND | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw .notWritable }
        handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        var info = stat()
        guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw .notWritable }
        size = Int(info.st_size)
        if size == 0 {
            try add(Self.title)
        } else if !Self.isOurs(folder) {
            throw .notOurs
        }
        guard fchmod(file, 0o600) == 0 else { throw .notWritable }
        guard size < largest else { throw .full }
    }

    func add(_ text: String, at date: Date) throws(Failure) {
        let time = date.formatted(
            .iso8601.year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false))
        try add("\(time)  \(text)\n")
    }

    private func add(_ line: String) throws(Failure) {
        let data = Data(line.utf8)
        guard size + data.count <= largest else { throw .full }
        do { try handle.write(contentsOf: data) } catch { throw .notWritable }
        size += data.count
    }

    static func isOurs(_ folder: String) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: url(in: folder)) else { return false }
        return (try? file.read(upToCount: title.utf8.count)) == Data(title.utf8)
    }

    /// For good: a file of keys has no place in the Trash.
    static func delete(in folder: String) -> Bool {
        guard isOurs(folder) else { return false }
        return (try? FileManager.default.removeItem(at: url(in: folder))) != nil
    }
}
