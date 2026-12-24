import CryptoKit
import Foundation
import ZonePadCore

/// A copy as it was on the clipboard.
struct NewClip: Sendable, Equatable {
    let text: String
    /// Pasteboard types and their data, the plain text included.
    let parts: [String: Data]
}

/// A row in the list.
struct Clip: Identifiable, Sendable, Equatable {
    let id: Int
    let title: String
}

/// The saved copies: the only place that reads or writes the history file.
actor ClipStore {
    enum Failure: Error { case unavailable }

    private static let version = 1

    static var defaultFile: URL {
        ConfigStore.defaultFile.deletingLastPathComponent().appending(path: "Clipboard/history.sqlite")
    }

    private let file: URL
    private var opened: Database?

    init(file: URL = ClipStore.defaultFile) {
        self.file = file
    }

    /// Saves a copy as the newest one. The same text again moves up instead of appearing twice.
    func add(_ clip: NewClip, limit: Int) throws {
        let hash = SHA256.hash(data: Data(clip.text.utf8)).map { String(format: "%02x", $0) }.joined()
        try use { (database) throws(Database.Failure) in
            try database.transaction { () throws(Database.Failure) in
                let row = try database.query(
                    """
                    INSERT INTO item (title, search, hash, position, copied_at)
                    VALUES (?, ?, ?, (SELECT IFNULL(MAX(position), 0) + 1 FROM item), ?)
                    ON CONFLICT (hash) DO UPDATE SET position = excluded.position, copied_at = excluded.copied_at
                    RETURNING id
                    """,
                    [
                        .text(ClipRules.title(of: clip.text)), .text(ClipRules.searchText(of: clip.text)),
                        .text(hash), .real(Date.now.timeIntervalSince1970),
                    ]
                ) { $0.int(0) }
                guard let id = row.first else { return }
                try database.run("DELETE FROM part WHERE item_id = ?", [.int(id)])
                for (type, data) in clip.parts {
                    try database.run(
                        "INSERT INTO part (item_id, type, data) VALUES (?, ?, ?)",
                        [.int(id), .text(type), .data(data)])
                }
                try Self.trim(database, to: limit)
            }
        }
    }

    /// The newest copies that contain every word of `query`.
    func clips(matching query: String, count: Int) throws -> [Clip] {
        let words = ClipRules.words(in: query)
        let filter =
            words.isEmpty ? "" : "WHERE " + words.map { _ in "instr(search, ?)" }.joined(separator: " AND ")
        return try use { (database) throws(Database.Failure) in
            try database.query(
                "SELECT id, title FROM item \(filter) ORDER BY position DESC LIMIT ?",
                words.map { .text($0) } + [.int(count)]
            ) { Clip(id: $0.int(0), title: $0.text(1)) }
        }
    }

    /// Everything that was copied, by pasteboard type.
    func parts(of id: Int) throws -> [String: Data] {
        let parts = try use { (database) throws(Database.Failure) in
            try database.query("SELECT type, data FROM part WHERE item_id = ?", [.int(id)]) {
                ($0.text(0), $0.data(1))
            }
        }
        return Dictionary(parts) { first, _ in first }
    }

    /// Makes a copy the newest one again.
    func moveToTop(_ id: Int) throws {
        try use { (database) throws(Database.Failure) in
            try database.run(
                "UPDATE item SET position = (SELECT MAX(position) + 1 FROM item) WHERE id = ?", [.int(id)])
        }
    }

    func trim(to limit: Int) throws {
        try use { (database) throws(Database.Failure) in try Self.trim(database, to: limit) }
    }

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
    }

    private static func trim(_ database: Database, to limit: Int) throws(Database.Failure) {
        guard limit != ClipboardSettings.unlimited else { return }
        try database.run(
            "DELETE FROM item WHERE id IN (SELECT id FROM item ORDER BY position DESC LIMIT -1 OFFSET ?)",
            [.int(limit)])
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
        if version == 0 {
            try database.transaction { () throws(Database.Failure) in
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
                try database.run("PRAGMA user_version = \(Self.version)")
            }
        }
        opened = database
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
        let name = "history-unreadable-\(Int(Date.now.timeIntervalSince1970)).sqlite"
        let copy = file.deletingLastPathComponent().appending(path: name)
        return (try? FileManager.default.moveItem(at: file, to: copy)) != nil
    }
}
