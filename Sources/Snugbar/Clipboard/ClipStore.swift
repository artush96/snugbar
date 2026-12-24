import CryptoKit
import Foundation
import SnugbarCore

/// The saved copies: the only place that reads or writes the history file.
actor ClipStore {
    enum Failure: Error { case unavailable }

    private static let version = 6
    /// Links in one copy.
    static let mostFiles = 1000
    /// Pictures in one copy that are read for words.
    private static let mostRead = 10
    private static let longestWords = 100_000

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
        let type: ClipType
        let title: String
        let search: String
        let identity: Data
        var size = 0
        var folder = ""
        var origin = ClipSource.unknown
    }

    /// Saves a copy as the newest one. The same thing again moves up instead of appearing twice.
    /// Files are saved as links: only their place, never their content.
    func add(_ clip: NewClip, from origin: ClipSource = .unknown, limits: ClipLimits) throws {
        switch clip {
        case .text(let text, let parts):
            var entry = Entry(
                kind: .text, type: ClipRules.type(of: text), title: ClipRules.title(of: text),
                search: ClipRules.searchText(of: text),
                identity: Data(text.utf8))
            entry.origin = origin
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
                kind: .image, type: .image, title: title, search: ClipRules.searchText(of: title),
                identity: picture)
            entry.origin = origin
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
        case .files(let urls): try add(urls, from: origin, limits: limits)
        }
    }

    private func add(_ urls: [URL], from origin: ClipSource, limits: ClipLimits) throws {
        guard let first = urls.first else { return }
        let paths = urls.map { $0.path(percentEncoded: false) }
        let words = urls.map(\.lastPathComponent) + [Strings.kindWords(forFileNamed: first.lastPathComponent)]
        var entry = Entry(
            kind: .files, type: ClipFiles.kind(ofFileNamed: first.lastPathComponent),
            title: Strings.filesTitle(first.lastPathComponent, others: urls.count - 1),
            search: ClipRules.searchText(of: words.joined(separator: " ")),
            identity: Data(paths.joined(separator: "\n").utf8))
        entry.origin = origin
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
                UPDATE item SET position = (SELECT MAX(position) + 1 FROM item), copied_at = ?1, made_at = ?1,
                    app = ?2, app_name = ?3, deleted = 0
                WHERE hash = ?4 RETURNING id
                """,
                [
                    .real(Date.now.timeIntervalSince1970), .text(entry.origin.id), .text(entry.origin.name),
                    .text(Self.hash(entry)),
                ]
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
                    INSERT INTO item (title, search, hash, position, copied_at, made_at, kind, size, folder, type,
                        app, app_name)
                    VALUES (?1, ?2, ?3, (SELECT IFNULL(MAX(position), 0) + 1 FROM item), ?4, ?4, ?5, ?6, ?7, ?8,
                        ?9, ?10)
                    ON CONFLICT (hash) DO UPDATE SET position = excluded.position, copied_at = excluded.copied_at,
                        made_at = excluded.made_at, app = excluded.app, app_name = excluded.app_name,
                        deleted = 0, words_read = 0
                    RETURNING id
                    """,
                    [
                        .text(entry.title), .text(entry.search), .text(Self.hash(entry)),
                        .real(Date.now.timeIntervalSince1970), .text(entry.kind.rawValue), .int(entry.size),
                        .text(entry.folder), .text(entry.type.rawValue), .text(entry.origin.id),
                        .text(entry.origin.name),
                    ]
                ) { $0.int(0) }
                guard let id = row.first else { return [String]() }
                try addDetails(database, id)
                return try Self.trim(database, to: limits)
            }
        }
        files.remove(removed)
    }

    /// The newest copies that contain every word of `query`, in the text or in the name.
    func clips(
        matching query: String, filter: HistoryFilter = .all, pinsFirst: Bool = true, count: Int
    ) throws -> [Clip] {
        let words = ClipRules.words(in: query)
        var rules = ["deleted = 0"]
        if filter == .pinned { rules.append("pinned = 1") }
        if let types = filter.types {
            rules.append("type IN (\(types.map { "'\($0.rawValue)'" }.joined(separator: ", ")))")
        }
        for index in words.indices {
            rules.append(
                "(instr(search, ?\(index + 1)) OR instr(name_search, ?\(index + 1))"
                    + " OR instr(words_search, ?\(index + 1)))")
        }
        // Folding may move letters by a few places, which is close enough here.
        let excerpt =
            words.isEmpty
            ? "''"
            : "iif(instr(words_search, ?1), substr(words, max(1, instr(words_search, ?1) - 20), 120), '')"
        return try use { (database) throws(Database.Failure) in
            try database.query(
                """
                SELECT id, title, kind, size, folder,
                    IFNULL((SELECT path FROM link WHERE item_id = item.id AND position = 0), ''),
                    type, name, pinned, item.position, words != '', \(excerpt),
                    app, app_name, iif(made_at > 0, made_at, copied_at), made_at > 0
                FROM item WHERE \(rules.joined(separator: " AND "))
                ORDER BY \(pinsFirst ? "pinned DESC, pin_order, " : "")item.position DESC LIMIT ?\(words.count + 1)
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
        return Clip(
            id: row.int(0), kind: kind, type: ClipType(rawValue: row.text(6)) ?? .text, title: row.text(1),
            name: row.text(7), isPinned: row.int(8) != 0, recency: row.int(9), size: row.int(3),
            source: source,
            hasWords: row.int(10) != 0, excerpt: ClipRules.title(of: row.text(11)),
            origin: ClipSource(id: row.text(12), name: row.text(13)),
            madeAt: Date(timeIntervalSince1970: row.real(14)), isTimeExact: row.int(15) != 0)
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
            let urls = try links(of: id)
            return !urls.isEmpty && urls.allSatisfy(ClipFiles.exists) ? .files(urls) : .gone
        }
    }

    /// Everything a copy holds, for reading. Nil when it is no longer saved.
    func details(of id: Int) throws -> ClipDetails? {
        let item = try use { (database) throws(Database.Failure) in
            try database.query(
                """
                SELECT kind, folder, (SELECT data FROM part WHERE item_id = item.id AND type = ?2)
                FROM item WHERE id = ?1
                """, [.int(id), .text(SavedClip.plainType)]
            ) { (kind: Clip.Kind(rawValue: $0.text(0)), folder: $0.text(1), text: $0.data(2)) }
        }.first
        guard let item, let kind = item.kind else { return nil }
        switch kind {
        case .text:
            let text = String(decoding: item.text, as: UTF8.self)
            return .text(shown: ClipRules.breakingLongLines(in: text), count: text.count)
        case .image: return .picture(ClipFiles.picture(in: files.folder(item.folder)))
        case .files: return .files(try links(of: id))
        }
    }

    private func links(of id: Int) throws -> [URL] {
        try use { (database) throws(Database.Failure) in
            try database.query("SELECT path FROM link WHERE item_id = ? ORDER BY position", [.int(id)]) {
                URL(filePath: $0.text(0))
            }
        }
    }

    // MARK: Words in pictures

    /// The newest picture nobody has read yet. It counts as read from now on, so a picture that makes macOS fail
    /// is never tried twice.
    func takeUnread() throws -> (id: Int, pictures: [URL])? {
        let next = try use { (database) throws(Database.Failure) in
            try database.query(
                """
                UPDATE item SET words_read = 1 WHERE id = (
                    SELECT id FROM item WHERE type = 'image' AND words_read = 0 AND deleted = 0
                    ORDER BY position DESC LIMIT 1)
                RETURNING id, folder
                """
            ) { (id: $0.int(0), folder: $0.text(1)) }.first
        }
        guard let next else { return nil }
        guard next.folder.isEmpty else {
            return (next.id, [ClipFiles.picture(in: files.folder(next.folder))])
        }
        let pictures = try links(of: next.id).filter {
            ClipFiles.kind(ofFileNamed: $0.lastPathComponent) == .image
        }
        return (next.id, Array(pictures.prefix(Self.mostRead)))
    }

    func setUnread(_ id: Int) throws { try update([id], "words_read = ?2", .int(0)) }

    func setWords(_ id: Int, _ words: String) throws {
        let words = String(words.prefix(Self.longestWords))
        try use { (database) throws(Database.Failure) in
            try database.run(
                "UPDATE item SET words = ?, words_search = ? WHERE id = ?",
                [.text(words), .text(ClipRules.searchText(of: words)), .int(id)])
        }
    }

    func words(of id: Int) throws -> String {
        try use { (database) throws(Database.Failure) in
            try database.query("SELECT words FROM item WHERE id = ?", [.int(id)]) { $0.text(0) }.first ?? ""
        }
    }

    /// Erases every word that was found in a picture.
    func forgetWords() throws {
        try use { (database) throws(Database.Failure) in
            try database.run(
                "UPDATE item SET words = '', words_search = '', words_read = 0 WHERE type = 'image'")
        }
    }

    // MARK: Changing

    /// Makes copies the newest ones again, the first of them on top.
    func moveToTop(_ ids: [Int]) throws {
        try update(
            ids.reversed(), "position = (SELECT MAX(position) + 1 FROM item), copied_at = ?2",
            .real(Date.now.timeIntervalSince1970))
    }

    /// Counts as used now, without changing the order.
    func setUsed(_ ids: [Int]) throws {
        try update(ids, "copied_at = ?2", .real(Date.now.timeIntervalSince1970))
    }

    /// Pinned copies are never removed by a limit.
    func setPinned(_ ids: [Int], _ isPinned: Bool) throws {
        // A new pin goes below the others. A name and a place belong to the pin.
        let last = "(SELECT IFNULL(MAX(pin_order), 0) + 1 FROM item WHERE pinned = 1)"
        try update(
            ids,
            isPinned
                ? "pinned = ?2, pin_order = \(last)"
                : "pinned = ?2, pin_order = 0, name = '', name_search = ''", .int(isPinned ? 1 : 0))
    }

    /// Puts these pins in this order. Others keep their places.
    func setPinOrder(_ ids: [Int]) throws {
        try use { (database) throws(Database.Failure) in
            try database.transaction { () throws(Database.Failure) in
                var places: [Int] = []
                for id in ids {
                    places += try database.query("SELECT pin_order FROM item WHERE id = ?", [.int(id)]) {
                        $0.int(0)
                    }
                }
                for (id, place) in zip(ids, places.sorted()) {
                    try database.run(
                        "UPDATE item SET pin_order = ? WHERE id = ? AND pinned = 1", [.int(place), .int(id)])
                }
            }
        }
    }

    func setName(_ id: Int, _ name: String) throws {
        try use { (database) throws(Database.Failure) in
            try database.run(
                "UPDATE item SET name = ?, name_search = ? WHERE id = ?",
                [.text(name), .text(ClipRules.searchText(of: name)), .int(id)])
        }
    }

    /// Hides copies until `purge`, so deleting can be undone.
    func setDeleted(_ ids: [Int], _ isDeleted: Bool) throws {
        try update(ids, "deleted = ?2", .int(isDeleted ? 1 : 0))
    }

    /// Really deletes the hidden copies.
    func purge() throws {
        files.remove(try use { (database) throws(Database.Failure) in try Self.purge(database) })
    }

    private static func purge(_ database: Database) throws(Database.Failure) -> [String] {
        try database.query("DELETE FROM item WHERE deleted = 1 RETURNING folder") { $0.text(0) }
    }

    /// - Parameter change: `?2` in it stands for `value`.
    private func update(_ ids: [Int], _ change: String, _ value: Database.Value) throws {
        try use { (database) throws(Database.Failure) in
            try database.transaction { () throws(Database.Failure) in
                for id in ids {
                    try database.run("UPDATE item SET \(change) WHERE id = ?1", [.int(id), value])
                }
            }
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
            try database.query("SELECT IFNULL(SUM(size), 0) FROM item WHERE deleted = 0") { $0.int(0) }.first
                ?? 0
        }
    }

    /// False until something was saved. Asking for anything else would create the file.
    nonisolated var hasFile: Bool { ClipFiles.exists(file) }

    func count() throws -> Int {
        try use { (database) throws(Database.Failure) in
            try database.query("SELECT COUNT(*) FROM item WHERE deleted = 0") { $0.int(0) }.first ?? 0
        }
    }

    /// - Parameter start: nil clears everything, however old.
    func clear(since start: Date? = nil, keepsPins: Bool = false) throws {
        let (rule, values) = Self.rule(since: start, keepsPins: keepsPins)
        let removed = try use { (database) throws(Database.Failure) in
            let removed = try database.query(
                "DELETE FROM item WHERE deleted = 1 OR (\(rule)) RETURNING folder", values
            ) { $0.text(0) }
            // Only makes the file smaller: what was deleted is already overwritten. It needs free space.
            try? database.run("VACUUM")
            return removed
        }
        files.remove(removed)
        if start == nil, !keepsPins { removeSetAside() }
    }

    /// How many copies `clear` would delete.
    func clearedCount(since start: Date?, keepsPins: Bool) throws -> Int {
        let (rule, values) = Self.rule(since: start, keepsPins: keepsPins)
        return try use { (database) throws(Database.Failure) in
            try database.query("SELECT COUNT(*) FROM item WHERE deleted = 0 AND \(rule)", values) {
                $0.int(0)
            }
            .first ?? 0
        }
    }

    private static func rule(since start: Date?, keepsPins: Bool) -> (String, [Database.Value]) {
        (
            // By when it was copied: using an old copy lately doesn't make it a new one.
            "iif(made_at > 0, made_at, copied_at) >= ?" + (keepsPins ? " AND pinned = 0" : ""),
            [.real(start?.timeIntervalSince1970 ?? -.greatestFiniteMagnitude)]
        )
    }

    /// The plus sign keeps SQLite from using the index for the list's order, which is slow for these questions.
    private static let countsInLimits = "+pinned = 0 AND deleted = 0"

    /// - Returns: the folders of the removed copies.
    private static func trim(
        _ database: Database, to limits: ClipLimits
    ) throws(Database.Failure) -> [String] {
        var removed: [String] = []
        if limits.age > 0 {
            removed += try database.query(
                "DELETE FROM item WHERE copied_at < ? AND \(countsInLimits) RETURNING folder",
                [.real(Date.now.timeIntervalSince1970 - Double(limits.age))]
            ) { $0.text(0) }
        }
        if limits.count != ClipboardSettings.unlimited {
            removed += try database.query(
                """
                DELETE FROM item WHERE id IN (
                    SELECT id FROM item WHERE \(countsInLimits) ORDER BY position DESC LIMIT -1 OFFSET ?)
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
                    SELECT id, SUM(size) OVER (ORDER BY position DESC) AS total FROM item
                    WHERE size > 0 AND \(countsInLimits))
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
        // A file from a newer Snugbar is left alone.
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
            }
            if version < 3 {
                for column in ["type", "name", "name_search"] {
                    try database.run("ALTER TABLE item ADD COLUMN \(column) TEXT NOT NULL DEFAULT ''")
                }
                for column in ["pinned", "deleted"] {
                    try database.run("ALTER TABLE item ADD COLUMN \(column) INTEGER NOT NULL DEFAULT 0")
                }
                // Every save looks at the stored pictures. In a long history most copies are not one.
                try database.run("CREATE INDEX item_stored ON item (position DESC) WHERE size > 0")
                try Self.addTypes(database)
            }
            if version < 4 {
                for column in ["words", "words_search"] {
                    try database.run("ALTER TABLE item ADD COLUMN \(column) TEXT NOT NULL DEFAULT ''")
                }
                try database.run("ALTER TABLE item ADD COLUMN words_read INTEGER NOT NULL DEFAULT 0")
                try database.run(
                    """
                    CREATE INDEX item_unread ON item (position DESC)
                    WHERE type = 'image' AND words_read = 0 AND deleted = 0
                    """)
            }
            if version < 5 {
                try database.run("ALTER TABLE item ADD COLUMN pin_order INTEGER NOT NULL DEFAULT 0")
                try database.run(
                    """
                    UPDATE item SET pin_order = (
                        SELECT COUNT(*) FROM item AS other WHERE other.pinned = 1 AND other.position >= item.position)
                    WHERE pinned = 1
                    """)
                try database.run("CREATE INDEX item_order ON item (pinned DESC, pin_order, position DESC)")
            }
            if version < 6 {
                for column in ["app", "app_name"] {
                    try database.run("ALTER TABLE item ADD COLUMN \(column) TEXT NOT NULL DEFAULT ''")
                }
                // `copied_at` also moves when a copy is used, so it can't say when it was made.
                try database.run("ALTER TABLE item ADD COLUMN made_at REAL NOT NULL DEFAULT 0")
            }
            if version < Self.version { try database.run("PRAGMA user_version = \(Self.version)") }
        }
        // Left over when Snugbar ended while the window was open.
        _ = try Self.purge(database)
        opened = database
        files.removeAll(
            except: Set(try database.query("SELECT folder FROM item WHERE folder != ''") { $0.text(0) }))
        return database
    }

    /// Finds out what older copies are. The title is enough: links and colours are short.
    private static func addTypes(_ database: Database) throws(Database.Failure) {
        let items = try database.query(
            """
            SELECT id, kind, title,
                IFNULL((SELECT path FROM link WHERE item_id = item.id AND position = 0), '') FROM item
            """
        ) { row in
            let type: ClipType =
                switch Clip.Kind(rawValue: row.text(1)) ?? .text {
                case .text: ClipRules.type(of: row.text(2))
                case .image: .image
                case .files: ClipFiles.kind(ofFileNamed: row.text(3))
                }
            return (id: row.int(0), type: type)
        }
        for item in items {
            try database.run(
                "UPDATE item SET type = ? WHERE id = ?", [.text(item.type.rawValue), .int(item.id)])
        }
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
        guard (try? FileManager.default.moveItem(at: file, to: copy)) != nil else { return false }
        // SQLite would apply this to the new file. Under the new name it can still help to rescue the old one.
        let journal = { (file: URL) in
            file.deletingLastPathComponent().appending(path: file.lastPathComponent + "-journal")
        }
        try? FileManager.default.moveItem(at: journal(file), to: journal(copy))
        return true
    }

    /// Damaged histories that were kept hold private copies too.
    private func removeSetAside() {
        let folder = file.deletingLastPathComponent()
        let names =
            (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        for name in names where name.hasPrefix("history-unreadable-") || name.hasPrefix("files-unreadable-") {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }
}
