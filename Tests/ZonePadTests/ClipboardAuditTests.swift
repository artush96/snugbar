import AppKit
import Testing
import ZonePadCore

@testable import ZonePad

private let everything = ClipLimits(count: 0)

private func newFile() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "zonepad-\(UUID())/Clipboard/history.sqlite")
}

private func text(_ text: String) -> NewClip {
    .text(text, parts: [SavedClip.plainType: Data(text.utf8)])
}

/// One test for each finding of the clipboard audit.
@MainActor
struct ClipboardAuditTests {
    private let pasteboard = NSPasteboard.withUniqueName()

    private final class Found { var clips: [(clip: NewClip, app: ClipSource)] = [] }

    private func watch() -> (ClipboardWatcher, Found) {
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        let found = Found()
        watcher.onCopy = { found.clips.append(($0, $1)) }
        watcher.start()
        return (watcher, found)
    }

    @Test func aSecretWhoseMarkComesLastIsNotSaved() async throws {
        let (watcher, found) = watch()
        let name = pasteboard.name.rawValue
        // Another app: it writes in steps on its own thread, whatever this one is doing.
        let isDone = AsyncStream<Void> { stream in
            Thread.detachNewThread {
                let pasteboard = NSPasteboard(name: .init(name))
                for _ in 0..<20 {
                    pasteboard.clearContents()
                    usleep(15_000)
                    pasteboard.setString("password", forType: .string)
                    usleep(15_000)
                    pasteboard.setString("", forType: .init("org.nspasteboard.ConcealedType"))
                    usleep(70_000)
                }
                stream.finish()
            }
        }
        for await _ in isDone {}
        await watcher.finishReading()
        watcher.stop()
        #expect(found.clips.isEmpty)
    }

    @Test func anAppThatWritesSlowlyLosesNothing() {
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        let found = Found()
        watcher.onCopy = { found.clips.append(($0, $1)) }
        watcher.skipCurrent()
        pasteboard.clearContents()
        watcher.readNow()
        #expect(found.clips.isEmpty && watcher.hasUnread)
        pasteboard.setString("late", forType: .string)
        watcher.readNow()
        #expect(found.clips.map(\.clip) == [text("late")])
        // An emptied clipboard isn't looked at for ever.
        pasteboard.clearContents()
        for _ in 0..<9 { watcher.readNow() }
        #expect(!watcher.hasUnread)
    }

    @Test func aCopyBelongsToTheAppThatWasLeft() async throws {
        let (watcher, found) = watch()
        pasteboard.clearContents()
        pasteboard.setString("password", forType: .string)
        watcher.notice(leaving: ClipSource(id: "com.apple.Passwords", name: "Passwords"))
        await watcher.finishReading()
        #expect(found.clips.isEmpty)
        let notes = ClipSource(id: "com.apple.Notes", name: "Notes")
        pasteboard.clearContents()
        pasteboard.setString("note", forType: .string)
        watcher.notice(leaving: notes)
        await watcher.finishReading()
        #expect(found.clips.map(\.app) == [notes])
        watcher.stop()
    }

    @Test func aCopyFromAPhoneIsNotFromTheAppInFront() async throws {
        let (watcher, found) = watch()
        pasteboard.clearContents()
        pasteboard.setString("from the phone", forType: .string)
        pasteboard.setData(Data(), forType: .init("com.apple.is-remote-clipboard"))
        await watcher.finishReading()
        watcher.stop()
        #expect(found.clips.map(\.app) == [.otherDevice])
    }

    @Test func aLongLinkOpensWhole() async throws {
        let link = "https://example.com/?" + String(repeating: "a=1&", count: 150) + "end=1"
        let store = ClipStore(file: newFile())
        try await store.add(text(link), limits: everything)
        var opened: [URL] = []
        let history = HistoryController(
            settings: ConfigStore(file: newFile()), store: store, runner: ActionRunner(),
            pasteboard: pasteboard,
            screenshots: ScreenshotWatcher { FileManager.default.temporaryDirectory },
            openLink: {
                opened.append($0)
                return true
            })
        await history.model.load()
        history.model.open()
        for _ in 0..<100 where opened.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(opened.map(\.absoluteString) == [link])
        history.stop()
    }

    @Test func filesThatCanStartSomethingAreOnlyShown() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "zonepad-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in [
            "a.scpt", "a.terminal", "a.inetloc", "a.fileloc", "a.workflow", "a.command", "a.shortcut",
        ] {
            let file = folder.appending(path: name)
            try Data("x".utf8).write(to: file)
            #expect(ClipFiles.runsCode(file), "\(name)")
        }
        let link = folder.appending(path: "Report.pdf")
        try FileManager.default.createSymbolicLink(
            at: link, withDestinationURL: URL(filePath: "/System/Applications/Notes.app"))
        #expect(ClipFiles.runsCode(link))
        let alias = folder.appending(path: "Letter.pdf")
        let data = try URL(filePath: "/System/Applications/Notes.app")
            .bookmarkData(options: .suitableForBookmarkFile)
        try URL.writeBookmarkData(data, to: alias)
        #expect(ClipFiles.runsCode(alias))
        #expect(ClipFiles.runsCode(folder.appending(path: "missing.pdf")))
        for name in ["a.pdf", "a.webloc", "a.txt", "a.png"] {
            let file = folder.appending(path: name)
            try Data("x".utf8).write(to: file)
            #expect(!ClipFiles.runsCode(file), "\(name)")
        }
    }

    @Test func clearingTheLastHourKeepsAnOldCopyThatWasUsed() async throws {
        let file = newFile()
        let store = ClipStore(file: file)
        try await store.add(text("old"), limits: everything)
        try await store.add(text("new"), limits: everything)
        try Database(file: file).run("UPDATE item SET made_at = 1000 WHERE title = 'old'")
        try await store.setUsed(try await store.clips(matching: "old", count: 1).map(\.id))
        let hourAgo = Date.now - 3600
        #expect(try await store.clearedCount(since: hourAgo, keepsPins: true) == 1)
        try await store.clear(since: hourAgo, keepsPins: true)
        #expect(try await store.clips(matching: "", count: 9).map(\.title) == ["old"])
    }

    @Test func clearingEverythingAlsoRemovesDamagedHistories() async throws {
        let file = newFile()
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(repeating: 7, count: 9000).write(to: file)
        let journal = folder.appending(path: "history.sqlite-journal")
        try Data("old journal".utf8).write(to: journal)
        let store = ClipStore(file: file)
        try await store.add(text("a"), limits: everything)
        func kept() throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: folder.path).filter {
                $0.contains("unreadable")
            }
        }
        #expect(try kept().contains { $0.hasSuffix(".sqlite") })
        try await store.clear(keepsPins: true)
        #expect(try !kept().isEmpty, "Only clearing everything removes them")
        try await store.clear()
        #expect(try kept().isEmpty)
        #expect(try await store.count() == 0)
    }

    @Test func aHistoryThatCannotBeReadIsNotCalledEmpty() async throws {
        let file = newFile()
        // A folder where the file should be: opening fails, as it does on a full disk.
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        let model = HistoryModel(store: ClipStore(file: file))
        await model.load()
        #expect(model.isUnreadable && model.clips.isEmpty)
        try FileManager.default.removeItem(at: file)
        await model.load()
        #expect(!model.isUnreadable)
    }
}
