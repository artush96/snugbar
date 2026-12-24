import CryptoKit
import Foundation
import ZonePadCore

/// The saved copies: the only place that reads or writes the history file.
actor ClipStore {
    enum Failure: Error { case unavailable }

    private static let version = 2
    /// Links in one copy.
    static let mostFiles = 1000

    static var defaultFile: URL {
        ConfigStore.defaultFile.deletingLastPathComponent().appending(path: "Clipboard/history.sqlite")
    }

    private let file: URL
    private let files: ClipFiles
    private var opened: Database?

    init(file: URL = ClipStore.defaultFile) {
        self.file = file
        files = ClipFiles(root: file.deletingLastPathComponent().appending(path: "files"))
    }

    /// What `add` needs to know about a copy, worked out before anything is written.
    private struct Entry {
        let kind: Clip.Kind
        let title: String
        let search: String
        let identity: Data
        var size = 0
        var folder = ""
    }

    /// Saves a copy as the newest one. The same thing again moves up instead of appearing twice.
    /// Files are saved as links: only their place, never their content.
    func add(_ clip: NewClip, limits: ClipLimits) throws {
        switch clip {
        case .text(let text, let parts):
            let entry = Entry(
                kind: .text, title: ClipRules.title(of: text), search: ClipRules.searchText(of: text),
                identity: Data(text.utf8))
            try insert(entry, limits: limits) { (database, id) throws(Database.Failure) in
                // The newest formats win when the same text is copied again.
                try database.run("DELETE FROM part WHERE item_id = ?", [.int(id)])
                for (type, data) in parts {
                    try database.run(
                        "INSERT INTO part (item_id, type, data) VALUES (?, ?, ?)",
                        [.int(id), .text(type), .data(data)])
                }
            }
        case .image(let picture):
            guard let pixels = ClipFiles.size(of: picture) else { return }
            let title = Strings.imageTitle(width: pixels.width, height: pixels.height)
            var entry = Entry(
                kind: .image, title: title, search: ClipRules.searchText(of: title), identity: picture)
            if try moveUp(entry) { return }
            let compact = ClipFiles.compact(picture)
            guard limits.space == 0 || compact.count <= limits.space else { return }
            entry.size = compact.count
            entry.folder = UUID().uuidString
            try files.write(compact, to: entry.folder)
            do {
                try insert(entry, limits: limits)
            } catch {
                files.remove([entry.folder])
                throw error
            }
        case .files(let urls): try add(urls, limits: limits)
        }
    }

    private func add(_ urls: [URL], limits: ClipLimits) throws {
        guard let first = urls.first else { return }
        let paths = urls.map { $0.path(percentEncoded: false) }
        let words = urls.map(\.lastPathComponent) + [Strings.kindWords(forFileNamed: first.lastPathComponent)]
        let entry = Entry(
            kind: .files, title: Strings.filesTitle(first.lastPathComponent, others: urls.count - 1),
            search: ClipRules.searchText(of: words.joined(separator: " ")),
            identity: Data(paths.joined(separator: "\n").utf8))
        try insert(entry, limits: limits) { (database, id) throws(Database.Failure) in
            try database.run("DELETE FROM link WHERE item_id = ?", [.int(id)])
            for (position, path) in paths.enumerated() {
                try database.run(
                    "INSERT INTO link (item_id, position, path) VALUES (?, ?, ?)",
                    [.int(id), .int(position), .text(path)])
            }
        }
    }

    private static func hash(_ entry: Entry) -> String {
        // Text keeps the form it had before there were other kinds.
        let kind = entry.kind == .text ? Data() : Data("\(entry.kind.rawValue)\n".utf8)
        return SHA256.hash(data: kind + entry.identity).map { String(format: "%02x", $0) }.joined()
    }

    /// - Returns: false when this was never copied before.
    private func moveUp(_ entry: Entry) throws -> Bool {
        try use { (database) throws(Database.Failure) in
            let moved = try database.query(
                """
                UPDATE item SET position = (SELECT MAX(position) + 1 FROM item), copied_at = ?
                WHERE hash = ? RETURNING id
                """, [.real(Date.now.timeIntervalSince1970), .text(Self.hash(entry))]
            ) { $0.int(0) }
            return !moved.isEmpty
        }
    }

    private func insert(
        _ entry: Entry, limits: ClipLimits,
        _ addDetails: (Database, Int) throws(Database.Failure) -> Void = { _, _ in }
    ) throws {
        let removed = try use { (database) throws(Database.Failure) in
            try database.transaction { () throws(Database.Failure) in
                let row = try database.query(
                    """
                    INSERT INTO item (title, search, hash, position, copied_at, kind, size, folder)
                    VALUES (?, ?, ?, (SELECT IFNULL(MAX(position), 0) + 1 FROM item), ?, ?, ?, ?)
                    ON CONFLICT (hash) DO UPDATE SET position = excluded.position, copied_at = excluded.copied_at
                    RETURNING id
                    """,
                    [
                        .text(entry.title), .text(entry.search), .text(Self.hash(entry)),
                        .real(Date.now.timeIntervalSince1970), .text(entry.kind.rawValue), .int(entry.size),
                        .text(entry.folder),
                    ]
                ) { $0.int(0) }
                guard let id = row.first else { return [String]() }
                try addDetails(database, id)
                return try Self.trim(database, to: limits)
            }
        }
        files.remove(removed)
    }

    /// The newest copies that contain every word of `query`.
    func clips(matching query: String, count: Int) throws -> [Clip] {
        let words = ClipRules.words(in: query)
        let filter =
            words.isEmpty ? "" : "WHERE " + words.map { _ in "instr(search, ?)" }.joined(separator: " AND ")
        return try use { (database) throws(Database.Failure) in
            try database.query(
                """
                SELECT id, title, kind, size, folder,
                    IFNULL((SELECT path FROM link WHERE item_id = item.id AND position = 0), '')
                FROM item \(filter) ORDER BY item.position DESC LIMIT ?
                """,
                words.map { .text($0) } + [.int(count)]
            ) { [files] in Self.clip($0, files: files) }
        }
    }

    private static func clip(_ row: Database.Row, files: ClipFiles) -> Clip {
        let kind = Clip.Kind(rawValue: row.text(2)) ?? .text
        let source: URL? =
            switch kind {
            case .text: nil
            case .image: ClipFiles.picture(in: files.folder(row.text(4)))
            case .files: URL(filePath: row.text(5))
            }
        return Clip(id: row.int(0), kind: kind, title: row.text(1), size: row.int(3), source: source)
    }

    /// Everything that was copied, ready for the clipboard. Nil when the copy is no longer saved.
    func contents(of id: Int) throws -> SavedClip? {
        let item = try use { (database) throws(Database.Failure) in
            try database.query("SELECT kind, folder FROM item WHERE id = ?", [.int(id)]) {
                (kind: Clip.Kind(rawValue: $0.text(0)), folder: $0.text(1))
            }
        }.first
        guard let item, let kind = item.kind else { return nil }
        switch kind {
        case .text:
            let parts = try use { (database) throws(Database.Failure) in
                try database.query("SELECT type, data FROM part WHERE item_id = ?", [.int(id)]) {
                    ($0.text(0), $0.data(1))
                }
            }
            return .text(Dictionary(parts) { first, _ in first })
        case .image:
            let picture = try? Data(contentsOf: ClipFiles.picture(in: files.folder(item.folder)))
            return picture.map(SavedClip.image) ?? .gone
        case .files:
            let urls = try use { (database) throws(Database.Failure) in
                try database.query("SELECT path FROM link WHERE item_id = ? ORDER BY position", [.int(id)]) {
                    URL(filePath: $0.text(0))
                }
            }
            return !urls.isEmpty && urls.allSatisfy(ClipFiles.exists) ? .files(urls) : .gone
        }
    }

    /// Makes a copy the newest one again.
    func moveToTop(_ id: Int) throws {
        try use { (database) throws(Database.Failure) in
            try database.run(
                "UPDATE item SET position = (SELECT MAX(position) + 1 FROM item), copied_at = ? WHERE id = ?",
                [.real(Date.now.timeIntervalSince1970), .int(id)])
        }
    }

    func trim(to limits: ClipLimits) throws {
        files.remove(try use { (database) throws(Database.Failure) in try Self.trim(database, to: limits) })
    }

    /// How many copies `trim` would delete. Changes nothing.
    func removedCount(by limits: ClipLimits) throws -> Int {
        try use { (database) throws(Database.Failure) in
            try database.run("BEGIN IMMEDIATE")
            defer { try? database.run("ROLLBACK") }
            return try Self.trim(database, to: limits).count
        }
    }

    /// Bytes of the stored pictures.
    func usedSpace() throws -> Int {
        try use { (database) throws(Database.Failure) in
            try database.query("SELECT IFNULL(SUM(size), 0) FROM item") { $0.int(0) }.first ?? 0
        }
    }

    /// False until something was saved. Asking for anything else would create the file.
    nonisolated var hasFile: Bool { ClipFiles.exists(file) }

    func count() throws -> Int {
        try use { (database) throws(Database.Failure) in
            try database.query("SELECT COUNT(*) FROM item") { $0.int(0) }.first ?? 0
        }
    }

    func clear() throws {
        try use { (database) throws(Database.Failure) in
            try database.run("DELETE FROM item")
            try database.run("VACUUM")
        }
        files.removeAll(except: [])
    }

    /// - Returns: the folders of the removed copies.
    private static func trim(
        _ database: Database, to limits: ClipLimits
    ) throws(Database.Failure) -> [String] {
        var removed: [String] = []
        if limits.age > 0 {
            removed += try database.query(
                "DELETE FROM item WHERE copied_at < ? RETURNING folder",
                [.real(Date.now.timeIntervalSince1970 - Double(limits.age))]
            ) { $0.text(0) }
        }
        if limits.count != ClipboardSettings.unlimited {
            removed += try database.query(
                """
                DELETE FROM item WHERE id IN (SELECT id FROM item ORDER BY position DESC LIMIT -1 OFFSET ?)
                RETURNING folder
                """, [.int(limits.count)]
            ) { $0.text(0) }
        }
        guard limits.space > 0 else { return removed }
        // The newest stored pictures that fit stay. Text and links are not affected.
        removed += try database.query(
            """
            DELETE FROM item WHERE id IN (
                SELECT id FROM (
                    SELECT id, SUM(size) OVER (ORDER BY position DESC) AS total FROM item WHERE size > 0)
                WHERE total > ?)
            RETURNING folder
            """, [.int(limits.space)]
        ) { $0.text(0) }
        return removed
    }

    // MARK: Opening

    private func use<Result>(_ work: (Database) throws(Database.Failure) -> Result) throws -> Result {
        do throws(Database.Failure) {
            return try work(try database())
        } catch {
            Log.clipboard.error("History file failed with code \(error.code, privacy: .public)")
            guard error.isDamage else { throw Failure.unavailable }
            // Never lose what might still be rescued: keep the file and start a new one.
            opened = nil
            guard setAside() else { throw Failure.unavailable }
            do { return try work(try database()) } catch { throw Failure.unavailable }
        }
    }

    private func database() throws(Database.Failure) -> Database {
        if let opened { return opened }
        prepareFile()
        let database = try Database(file: file)
        // Deleted copies are overwritten with zeros, not only forgotten.
        try database.run("PRAGMA secure_delete = ON")
        try database.run("PRAGMA foreign_keys = ON")
        let version = try database.query("PRAGMA user_version") { $0.int(0) }.first ?? 0
        // A file from a newer ZonePad is left alone.
        guard version <= Self.version else { throw Database.Failure(code: 1) }
        try database.transaction { () throws(Database.Failure) in
            if version < 1 {
                try database.run(
                    """
                    CREATE TABLE item (
                        id INTEGER PRIMARY KEY, title TEXT NOT NULL, search TEXT NOT NULL,
                        hash TEXT NOT NULL UNIQUE, position INTEGER NOT NULL, copied_at REAL NOT NULL)
                    """)
                try database.run("CREATE INDEX item_position ON item (position DESC)")
                try database.run(
                    """
                    CREATE TABLE part (
                        item_id INTEGER NOT NULL REFERENCES item (id) ON DELETE CASCADE, type TEXT NOT NULL,
                        data BLOB NOT NULL, PRIMARY KEY (item_id, type))
                    """)
            }
            if version < 2 {
                try database.run("ALTER TABLE item ADD COLUMN kind TEXT NOT NULL DEFAULT 'text'")
                try database.run("ALTER TABLE item ADD COLUMN size INTEGER NOT NULL DEFAULT 0")
                try database.run("ALTER TABLE item ADD COLUMN folder TEXT NOT NULL DEFAULT ''")
                try database.run(
                    """
                    CREATE TABLE link (
                        item_id INTEGER NOT NULL REFERENCES item (id) ON DELETE CASCADE,
                        position INTEGER NOT NULL, path TEXT NOT NULL, PRIMARY KEY (item_id, position))
                    """)
                try database.run("PRAGMA user_version = \(Self.version)")
            }
        }
        opened = database
        files.removeAll(
            except: Set(try database.query("SELECT folder FROM item WHERE folder != ''") { $0.text(0) }))
        return database
    }

    /// Makes the folder and file readable by this user only. SQLite gives its helper files the same rights.
    private func prepareFile() {
        let manager = FileManager.default
        let folder = file.deletingLastPathComponent()
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        try? manager.setAttributes(
            [.posixPermissions: 0o700], ofItemAtPath: folder.path(percentEncoded: false))
        let path = file.path(percentEncoded: false)
        if !manager.fileExists(atPath: path) { manager.createFile(atPath: path, contents: nil) }
        try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
    }

    private func setAside() -> Bool {
        let stamp = Int(Date.now.timeIntervalSince1970)
        let folder = file.deletingLastPathComponent()
        let copy = folder.appending(path: "history-unreadable-\(stamp).sqlite")
        // First, or the new history would remove these files as belonging to nothing.
        if ClipFiles.exists(files.root) {
            let kept = folder.appending(path: "files-unreadable-\(stamp)")
            guard (try? FileManager.default.moveItem(at: files.root, to: kept)) != nil else { return false }
        }
        return (try? FileManager.default.moveItem(at: file, to: copy)) != nil
    }
}
