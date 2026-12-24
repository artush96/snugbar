import AppKit
import SnugbarCore
import Testing

@testable import Snugbar

private func newFile() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "snugbar-\(UUID())/Clipboard/history.sqlite")
}

private func clip(_ text: String) -> NewClip {
    .text(text, parts: ["public.utf8-plain-text": Data(text.utf8)])
}

private func picture(_ width: Int, _ height: Int, type: NSBitmapImageRep.FileType = .png) throws -> Data {
    let image = try #require(
        NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    return try #require(image.representation(using: type, properties: [:]))
}

struct ClipStoreTests {
    private func titles(_ store: ClipStore, _ query: String = "", count: Int = 1000) async throws -> [String]
    {
        try await store.clips(matching: query, count: count).map(\.title)
    }

    @Test func newestComesFirstAndNothingAppearsTwice() async throws {
        let store = ClipStore(file: newFile())
        for text in ["one", "two", "three", "one"] {
            try await store.add(clip(text), limits: ClipLimits(count: 100))
        }
        #expect(try await titles(store) == ["one", "three", "two"])
        let last = try #require(try await store.clips(matching: "two", count: 1).first)
        try await store.moveToTop([last.id])
        #expect(try await titles(store) == ["two", "one", "three"])
    }

    @Test func theLimitRemovesTheOldest() async throws {
        let store = ClipStore(file: newFile())
        for number in 1...60 { try await store.add(clip("copy \(number)"), limits: ClipLimits(count: 50)) }
        #expect(try await store.count() == 50)
        #expect(try await titles(store).last == "copy 11")
        try await store.trim(to: ClipLimits(count: 3))
        #expect(try await titles(store) == ["copy 60", "copy 59", "copy 58"])
        for number in 1...200 {
            try await store.add(
                clip("more \(number)"), limits: ClipLimits(count: ClipboardSettings.unlimited))
        }
        #expect(try await store.count() == 203)
    }

    @Test func oldCopiesAreRemovedUnlessTheyWereUsed() async throws {
        let file = newFile()
        let store = ClipStore(file: file)
        for text in ["unused", "used", "new"] {
            try await store.add(clip(text), limits: ClipLimits(count: 0))
        }
        let twoDaysAgo = Date.now.timeIntervalSince1970 - 2 * 86_400
        try Database(file: file).run(
            "UPDATE item SET copied_at = ? WHERE title != 'new'", [.real(twoDaysAgo)])
        let used = try #require(
            try await store.clips(matching: "used", count: 9).first { $0.title == "used" })
        try await store.moveToTop([used.id])
        let limits = ClipLimits(count: 0, age: 86_400)
        #expect(try await store.removedCount(by: limits) == 1)
        #expect(try await store.count() == 3)
        try await store.trim(to: limits)
        #expect(try await titles(store) == ["used", "new"])
    }

    @Test func unlimitedSpaceKeepsEveryPicture() async throws {
        let store = ClipStore(file: newFile())
        for width in 10...12 {
            try await store.add(.image(try picture(width, 10)), limits: ClipLimits(count: 0, space: 0))
        }
        #expect(try await store.count() == 3)
        #expect(try await store.usedSpace() > 0)
        #expect(try await store.removedCount(by: ClipLimits(count: 0, space: 1)) == 3)
    }

    @Test func searchNeedsEveryWordInAnyOrder() async throws {
        let store = ClipStore(file: newFile())
        for text in ["Meet at the Café on Friday", "Friday invoice", "100% _done_", "Բարեւ աշխարհ"] {
            try await store.add(clip(text), limits: ClipLimits(count: 100))
        }
        #expect(try await titles(store, "friday CAFE") == ["Meet at the Café on Friday"])
        #expect(try await titles(store, "fri").count == 2)
        #expect(try await titles(store, "ԲԱՐԵՒ") == ["Բարեւ աշխարհ"])
        #expect(try await titles(store, "%") == ["100% _done_"])
        #expect(try await titles(store, "' OR 1=1 --").isEmpty)
    }

    @Test func everyFormatComesBackUnchanged() async throws {
        let file = newFile()
        let parts = ["public.utf8-plain-text": Data("a\u{0}b".utf8), "public.rtf": Data([0, 1, 255])]
        try await ClipStore(file: file).add(.text("a\u{0}b", parts: parts), limits: ClipLimits(count: 100))
        // A second store is what happens after quitting and opening again.
        let store = ClipStore(file: file)
        let saved = try #require(try await store.clips(matching: "", count: 1).first)
        #expect(try await store.contents(of: saved.id) == .text(parts))
    }

    @Test func clearingLeavesNoTraceInTheFile() async throws {
        let file = newFile()
        let store = ClipStore(file: file)
        try await store.add(clip("find-this-secret-text"), limits: ClipLimits(count: 100))
        #expect(try Data(contentsOf: file).contains(Data("find-this-secret-text".utf8)))
        try await store.clear()
        #expect(try await store.count() == 0)
        #expect(try !Data(contentsOf: file).contains(Data("find-this-secret-text".utf8)))
    }

    @Test func aCopyRemovedByTheLimitIsErased() async throws {
        let file = newFile()
        let store = ClipStore(file: file)
        try await store.add(clip("find-this-secret-text"), limits: ClipLimits(count: 1))
        try await store.add(clip("newer"), limits: ClipLimits(count: 1))
        #expect(try !Data(contentsOf: file).contains(Data("find-this-secret-text".utf8)))
    }

    @Test func onlyThisUserCanReadTheFile() async throws {
        let file = newFile()
        try await ClipStore(file: file).add(clip("one"), limits: ClipLimits(count: 100))
        func rights(_ url: URL) throws -> Int? {
            try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))[
                .posixPermissions]
                as? Int
        }
        #expect(try rights(file) == 0o600)
        #expect(try rights(file.deletingLastPathComponent()) == 0o700)
    }

    @Test func aDamagedFileIsKeptAsideAndANewOneStarts() async throws {
        let file = newFile()
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(repeating: 7, count: 5000).write(to: file)
        let store = ClipStore(file: file)
        try await store.add(clip("after"), limits: ClipLimits(count: 100))
        #expect(try await titles(store) == ["after"])
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        #expect(names.contains { $0.hasPrefix("history-unreadable-") })
    }

    @Test func filesAreLinksToWhereTheyAre() async throws {
        let file = newFile()
        let folder = file.deletingLastPathComponent().deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let video = folder.appending(path: "Evening hills.mov")
        let note = folder.appending(path: "note.txt")
        for url in [video, note] { try Data("content-of-the-file".utf8).write(to: url) }
        let store = ClipStore(file: file)
        try await store.add(.files([video, note]), limits: ClipLimits(count: 100))
        let saved = try #require(try await store.clips(matching: "VIDEO", count: 1).first)
        #expect(saved.title == "Evening hills.mov and 1 more")
        #expect(saved.size == 0 && saved.source == video)
        #expect(try await store.contents(of: saved.id) == .files([video, note]))
        // Nothing of the file itself was saved.
        let names = try FileManager.default.subpathsOfDirectory(
            atPath: file.deletingLastPathComponent().path(percentEncoded: false))
        #expect(names == ["history.sqlite"])
        #expect(try !Data(contentsOf: file).contains(Data("content-of-the-file".utf8)))
        // A changed file is still the same link.
        try Data("changed".utf8).write(to: note)
        try await store.add(.files([video, note]), limits: ClipLimits(count: 100))
        #expect(try await store.count() == 1)
        try FileManager.default.removeItem(at: note)
        #expect(try await store.contents(of: saved.id) == .gone)
    }

    @Test func aPictureWithoutAFileIsStored() async throws {
        let file = newFile()
        let store = ClipStore(file: file)
        let tiff = try picture(64, 40, type: .tiff)
        for _ in 0..<2 { try await store.add(.image(tiff), limits: ClipLimits(count: 100)) }
        let saved = try #require(try await store.clips(matching: "image 64", count: 9).first)
        #expect(try await store.count() == 1)
        #expect(saved.title == "Image 64 × 40")
        #expect(saved.size > 0 && saved.size < tiff.count)
        guard case .image(let data) = try await store.contents(of: saved.id) else {
            Issue.record("No picture")
            return
        }
        #expect(ClipFiles.type(of: data) == .png)
        #expect(try #require(ClipFiles.size(of: data)) == (64, 40))
        try await store.add(.image(Data("no picture".utf8)), limits: ClipLimits(count: 100))
        #expect(try await store.count() == 1)
        try await store.clear()
        #expect(!ClipFiles.exists(try #require(saved.source)))
    }

    @Test func oldPicturesMakeRoomButTextStays() async throws {
        let store = ClipStore(file: newFile())
        try await store.add(clip("old text"), limits: ClipLimits(count: 0))
        for width in [10, 11, 12] {
            try await store.add(.image(try picture(width, 10)), limits: ClipLimits(count: 0))
        }
        let pictures = try await store.clips(matching: "image", count: 9)
        let twoNewest = pictures[0].size + pictures[1].size
        try await store.trim(to: ClipLimits(count: 0, space: twoNewest))
        #expect(try await titles(store) == ["Image 12 × 10", "Image 11 × 10", "old text"])
        #expect(!ClipFiles.exists(try #require(pictures[2].source)))
        #expect(ClipFiles.exists(try #require(pictures[1].source)))
    }

    @Test func aHistoryFromTheFirstVersionStillOpens() async throws {
        let file = newFile()
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let old = try Database(file: file)
        try old.run(
            """
            CREATE TABLE item (
                id INTEGER PRIMARY KEY, title TEXT NOT NULL, search TEXT NOT NULL,
                hash TEXT NOT NULL UNIQUE, position INTEGER NOT NULL, copied_at REAL NOT NULL)
            """)
        try old.run("CREATE INDEX item_position ON item (position DESC)")
        try old.run(
            """
            CREATE TABLE part (
                item_id INTEGER NOT NULL REFERENCES item (id) ON DELETE CASCADE, type TEXT NOT NULL,
                data BLOB NOT NULL, PRIMARY KEY (item_id, type))
            """)
        // The hash the first version wrote for "kept".
        let hash = "79f076abdd19a752db7267bfff2f9022161d120dea919fdaca2ffdfc24ca8c96"
        try old.run("INSERT INTO item VALUES (1, 'kept', 'kept', ?, 1, 0)", [.text(hash)])
        try old.run("INSERT INTO part VALUES (1, 'public.utf8-plain-text', ?)", [.data(Data("kept".utf8))])
        try old.run("PRAGMA user_version = 1")
        let store = ClipStore(file: file)
        #expect(try await titles(store) == ["kept"])
        #expect(try await store.contents(of: 1) == .text(["public.utf8-plain-text": Data("kept".utf8)]))
        try await store.add(.files([URL(filePath: "/tmp/new.txt")]), limits: ClipLimits(count: 100))
        #expect(try await titles(store) == ["new.txt", "kept"])
        try await store.add(clip("kept"), limits: ClipLimits(count: 100))
        #expect(try await titles(store) == ["kept", "new.txt"])
    }

    @Test func picturesThatBelongToNothingAreRemoved() async throws {
        let file = newFile()
        let files = ClipFiles(root: file.deletingLastPathComponent().appending(path: "files"))
        let lost = UUID().uuidString
        try files.write(Data([1]), to: lost)
        _ = try await ClipStore(file: file).count()
        #expect(!ClipFiles.exists(files.folder(lost)))
    }

    @Test func aFileFromANewerVersionIsNotTouched() async throws {
        let file = newFile()
        try await ClipStore(file: file).add(clip("one"), limits: ClipLimits(count: 100))
        try Database(file: file).run("PRAGMA user_version = 99")
        let before = try Data(contentsOf: file)
        await #expect(throws: ClipStore.Failure.self) { try await ClipStore(file: file).count() }
        #expect(try Data(contentsOf: file) == before)
    }

    /// Prints how long an unlimited history takes. Run with SNUGBAR_BENCH=1.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNUGBAR_BENCH"] != nil))
    func hundredThousandCopies() async throws {
        let file = newFile()
        let store = ClipStore(file: file)
        _ = try await store.count()
        let database = try Database(file: file)
        let filler = "The quick report about the garden, the invoice and a longer sentence for size. "
        try database.transaction { () throws(Database.Failure) in
            for number in 0..<100_000 {
                let text = "\(number) " + String(repeating: filler, count: 1 + number % 5)
                try database.run(
                    "INSERT INTO item (title, search, hash, position, copied_at) VALUES (?, ?, ?, ?, 0)",
                    [
                        .text(ClipRules.title(of: text)), .text(ClipRules.searchText(of: text)),
                        .text("\(number)"), .int(number),
                    ])
            }
        }
        let clock = ContinuousClock()
        for query in ["", "garden", "77777", "nothing like this", "invoice 4242"] {
            let time = try await clock.measure { _ = try await store.clips(matching: query, count: 100) }
            print("BENCH '\(query)' \(time)")
        }
        let adding = try await clock.measure {
            try await store.add(clip("new"), limits: ClipLimits(count: 0))
        }
        print("BENCH add \(adding)")
    }
}

@MainActor
struct ClipboardWatcherTests {
    private let pasteboard = NSPasteboard.withUniqueName()

    private func copies(_ write: (NSPasteboard) -> Void) -> [NewClip] {
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        var found: [NewClip] = []
        watcher.onCopy = { clip, _ in found.append(clip) }
        watcher.skipCurrent()
        pasteboard.clearContents()
        write(pasteboard)
        watcher.readNow()
        watcher.readNow()
        return found
    }

    @Test func aCopyIsReportedOnceWithItsFormats() {
        let found = copies {
            $0.setString("Hello", forType: .string)
            $0.setData(Data("<b>Hello</b>".utf8), forType: .html)
        }
        #expect(found.count == 1)
        let parts = ["public.utf8-plain-text": Data("Hello".utf8), "public.html": Data("<b>Hello</b>".utf8)]
        #expect(found.first == .text("Hello", parts: parts))
    }

    @Test func secretsAndEmptyTextAreSkipped() {
        #expect(
            copies {
                $0.setString("password", forType: .string)
                $0.setString("", forType: .init("org.nspasteboard.ConcealedType"))
            }.isEmpty)
        #expect(copies { $0.setString(" \n ", forType: .string) }.isEmpty)
        #expect(
            copies {
                $0.writeObjects([URL(filePath: "/tmp/a.txt") as NSURL])
                $0.setString("", forType: .init("org.nspasteboard.ConcealedType"))
            }.isEmpty)
    }

    @Test func filesPicturesAndTextAreToldApart() throws {
        let image = try picture(4, 3)
        let files = [URL(filePath: "/tmp/a.txt"), URL(filePath: "/tmp/b c.mov")]
        #expect(copies { $0.writeObjects(files.map { $0 as NSURL }) } == [.files(files)])
        #expect(copies { $0.setData(image, forType: .png) } == [.image(image)])
        // A browser adds the address, a spreadsheet adds the text of its cells.
        for (text, isPicture) in [("https://example.com/a.png", true), ("Total 41", false)] {
            let found = copies {
                $0.setString(text, forType: .string)
                $0.setData(image, forType: .png)
            }
            #expect((found == [.image(image)]) == isPicture)
        }
    }

    @Test func skippingLeavesOutOneCopyOnly() {
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        var found: [String] = []
        watcher.onCopy = { clip, _ in if case .text(let text, _) = clip { found.append(text) } }
        watcher.skipsNext = true
        for text in ["one", "two"] {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            watcher.readNow()
        }
        #expect(found == ["two"])
    }

    @Test func onlyTheChosenKindsAreSaved() throws {
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        var count = 0
        watcher.onCopy = { _, _ in count += 1 }
        let image = try picture(4, 3)
        let writes: [(WritableKeyPath<ClipboardSettings, Bool>, (NSPasteboard) -> Void)] = [
            (\.savesText, { $0.setString("text", forType: .string) }),
            (\.savesImages, { $0.setData(image, forType: .png) }),
            (\.savesFiles, { $0.writeObjects([URL(filePath: "/tmp/a.txt") as NSURL]) }),
        ]
        for (path, write) in writes {
            for isOn in [false, true] {
                watcher.settings[keyPath: path] = isOn
                count = 0
                pasteboard.clearContents()
                write(pasteboard)
                watcher.readNow()
                #expect(count == (isOn ? 1 : 0))
            }
        }
    }

    @Test func whatIsAlreadyThereIsNotSaved() {
        pasteboard.clearContents()
        pasteboard.setString("before", forType: .string)
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        var count = 0
        watcher.onCopy = { _, _ in count += 1 }
        watcher.start()
        watcher.readNow()
        watcher.stop()
        #expect(count == 0)
    }
}

@MainActor
struct HistoryTests {
    private final class Runner: ActionRunning {
        var actions: [ZoneAction] = []
        func run(_ action: ZoneAction) async throws(ActionFailure) { actions.append(action) }
    }

    /// The tests never look at the user's own folders.
    private var noScreenshots: ScreenshotWatcher {
        let empty = FileManager.default.temporaryDirectory.appending(path: "snugbar-none")
        return ScreenshotWatcher { empty }
    }

    private func filled(_ texts: [String]) async throws -> (ClipStore, HistoryModel) {
        let store = ClipStore(file: newFile())
        for text in texts { try await store.add(clip(text), limits: ClipLimits(count: 0)) }
        let model = HistoryModel(store: store)
        await model.load()
        return (store, model)
    }

    @Test func arrowsStopAtBothEnds() async throws {
        let (_, model) = try await filled(["a", "b", "c"])
        #expect(model.selection == model.clips[0].id)
        model.move(by: -1)
        #expect(model.selection == model.clips[0].id)
        model.move(by: 8)
        #expect(model.selection == model.clips[2].id)
    }

    @Test func escapeClearsTheSearchThenCloses() async throws {
        let (_, model) = try await filled(["a"])
        var commands: [HistoryModel.Command] = []
        model.onCommand = { commands.append($0) }
        model.query = "x"
        model.cancel()
        #expect(model.query.isEmpty && commands.isEmpty)
        model.cancel()
        #expect(commands == [.close])
    }

    @Test func returnUsesTheChosenRow() async throws {
        let (_, model) = try await filled(["a", "b"])
        var commands: [HistoryModel.Command] = []
        model.onCommand = { commands.append($0) }
        model.move(by: 1)
        model.use(pastes: false)
        #expect(commands == [.use([model.clips[1]], pastes: false, plain: false)])
    }

    @Test func aLongHistoryLoadsInPieces() async throws {
        let (_, model) = try await filled((1...150).map { "copy \($0)" })
        #expect(model.clips.count == 100)
        model.showed(model.clips[99])
        for _ in 0..<100 where model.clips.count < 150 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.clips.count == 150)
    }

    @Test func aCopyGoesFromTheClipboardToTheListAndBack() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        let settings = ConfigStore(file: newFile())
        settings.edit { $0.settings.clipboard.isOn = true }
        let store = ClipStore(file: newFile())
        let runner = Runner()
        let history = HistoryController(
            settings: settings, store: store, runner: runner, pasteboard: pasteboard,
            screenshots: noScreenshots)
        for text in ["first", "second"] {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            try await Task.sleep(for: .milliseconds(500))
        }
        await history.model.load()
        #expect(history.model.clips.map(\.title) == ["second", "first"])
        history.model.canPaste = true
        history.model.use(history.model.clips[1])
        for _ in 0..<100 where runner.actions.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(pasteboard.string(forType: .string) == "first")
        #expect(runner.actions == [.shortcut(ShortcutPreset.paste.shortcut)])
        try await Task.sleep(for: .milliseconds(400))
        await history.model.load()
        #expect(history.model.clips.map(\.title) == ["first", "second"])
        var fewer = ClipboardSettings()
        fewer.limit = 1
        #expect(await history.removedCount(by: fewer) == 1)
        #expect(await history.removedCount(by: ClipboardSettings()) == 0)
        #expect(try await store.count() == 2)
        history.stop()
    }

    @Test func everyKindGoesBackOnTheClipboard() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        let image = try picture(8, 6)
        pasteboard.write([.image(image)])
        #expect(pasteboard.data(forType: .png) == image)
        let tiff = try #require(pasteboard.data(forType: .tiff))
        #expect(try #require(ClipFiles.size(of: tiff)) == (8, 6))
        let file = URL(filePath: "/tmp/b c.mov")
        pasteboard.write([.files([file])])
        #expect(pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] == [file])
        #expect(pasteboard.data(forType: .png) == nil)
    }

    @Test func aFileThatIsGoneIsNotPasted() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.setString("untouched", forType: .string)
        let store = ClipStore(file: newFile())
        let missing = URL(filePath: "/tmp/snugbar-\(UUID()).png")
        try await store.add(.files([missing]), limits: ClipLimits(count: 100))
        let runner = Runner()
        let history = HistoryController(
            settings: ConfigStore(file: newFile()), store: store, runner: runner, pasteboard: pasteboard,
            screenshots: noScreenshots)
        await history.model.load()
        let clip = try #require(history.model.clips.first)
        history.model.use(clip)
        for _ in 0..<100 where history.model.missing == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(history.model.missing == clip.id)
        #expect(pasteboard.string(forType: .string) == "untouched")
        #expect(runner.actions.isEmpty)
    }

    /// Writes a file the way macOS does: first with a hidden name, then marked and renamed.
    private func takeScreenshot(_ name: String, in folder: URL, marked: Bool = true) throws -> URL {
        let hidden = folder.appending(path: ".\(name)")
        let file = folder.appending(path: name)
        try picture(20, 10).write(to: hidden)
        if marked {
            let mark = "com.apple.metadata:kMDItemIsScreenCapture"
            #expect(setxattr(hidden.path(percentEncoded: false), mark, [1], 1, 0, 0) == 0)
        }
        try FileManager.default.moveItem(at: hidden, to: file)
        return file
    }

    @Test func aScreenshotIsReadyToPasteAndFirstInTheList() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "snugbar-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = try takeScreenshot("Old.png", in: folder)
        let pasteboard = NSPasteboard.withUniqueName()
        let settings = ConfigStore(file: newFile())
        settings.edit { $0.settings.clipboard.isOn = true }
        let history = HistoryController(
            settings: settings, store: ClipStore(file: newFile()), runner: Runner(), pasteboard: pasteboard,
            screenshots: ScreenshotWatcher { folder })
        func titles() async throws -> [String] {
            try await Task.sleep(for: .milliseconds(700))
            await history.model.load()
            return history.model.clips.map(\.title)
        }
        pasteboard.clearContents()
        pasteboard.setString("before", forType: .string)
        #expect(try await titles() == ["before"])

        let file = try takeScreenshot("Shot é 1.png", in: folder)
        #expect(try await titles() == ["Shot é 1.png", "before"])
        #expect(pasteboard.data(forType: .png) == (try Data(contentsOf: file)))
        let copied = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL]
        #expect(copied?.first?.lastPathComponent == "Shot é 1.png")
        #expect(history.model.clips[0].size == 0)

        // Neither an ordinary picture nor an old screenshot that is renamed.
        _ = try takeScreenshot("Holiday.png", in: folder, marked: false)
        try FileManager.default.moveItem(at: old, to: folder.appending(path: "Older.png"))
        #expect(try await titles().count == 2)

        // A copy made after the screenshot, while macOS still shows its small preview, is not replaced.
        let hidden = folder.appending(path: ".Shot 2.png")
        try picture(20, 10).write(to: hidden)
        try await Task.sleep(for: .milliseconds(50))
        pasteboard.clearContents()
        pasteboard.setString("newer", forType: .string)
        try await Task.sleep(for: .milliseconds(400))
        setxattr(
            hidden.path(percentEncoded: false), "com.apple.metadata:kMDItemIsScreenCapture", [1], 1, 0, 0)
        try FileManager.default.moveItem(at: hidden, to: folder.appending(path: "Shot 2.png"))
        #expect(try await titles().first == "Shot 2.png")
        #expect(pasteboard.string(forType: .string) == "newer")

        settings.edit { $0.settings.clipboard.copiesScreenshots = false }
        try await Task.sleep(for: .milliseconds(100))
        _ = try takeScreenshot("Shot 3.png", in: folder)
        #expect(try await titles().count == 4)
        history.stop()
    }

    /// Other tests may keep the main thread busy, so a fixed pause is not enough.
    private func waitUntil(_ isDone: () -> Bool) async throws {
        for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func aFolderThatIsRefusedIsReported() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "snugbar-\(UUID())")
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0])
        let watcher = ScreenshotWatcher { folder }
        var answers: [Bool] = []
        watcher.onAccessChanged = { answers.append($0) }
        watcher.start()
        try await waitUntil { answers.count == 1 }
        #expect(answers == [false])
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700], ofItemAtPath: folder.path(percentEncoded: false))
        watcher.retry()
        try await waitUntil { answers.count == 2 }
        #expect(answers == [false, true])
        watcher.stop()
    }

    @Test func nothingIsSavedWhilePaused() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        let settings = ConfigStore(file: newFile())
        settings.edit { $0.settings.clipboard.isOn = true }
        let store = ClipStore(file: newFile())
        let history = HistoryController(
            settings: settings, store: store, runner: Runner(), pasteboard: pasteboard,
            screenshots: noScreenshots)
        for (text, isPaused) in [("before", false), ("during", true), ("after", false)] {
            history.setPaused(isPaused)
            try await Task.sleep(for: .milliseconds(100))
            #expect(history.model.isPaused == isPaused)
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            try await Task.sleep(for: .milliseconds(450))
        }
        #expect(try await store.clips(matching: "", count: 9).map(\.title) == ["after", "before"])
        history.stop()
    }

    @Test func theHistoryIsClearedOnQuitOnlyWhenAsked() async throws {
        for clears in [false, true] {
            let settings = ConfigStore(file: newFile())
            settings.edit { $0.settings.clipboard.clearsOnQuit = clears }
            let file = newFile()
            let history = HistoryController(
                settings: settings, store: ClipStore(file: file), runner: Runner(),
                pasteboard: .withUniqueName(), screenshots: noScreenshots)
            try await ClipStore(file: file).add(clip("one"), limits: ClipLimits(count: 100))
            await history.finish()
            #expect(try await ClipStore(file: file).count() == (clears ? 0 : 1))
            // After a crash the next start does it.
            try await ClipStore(file: file).add(clip("two"), limits: ClipLimits(count: 100))
            let next = HistoryController(
                settings: settings, store: ClipStore(file: file), runner: Runner(),
                pasteboard: .withUniqueName(), screenshots: noScreenshots)
            #expect(await next.removedCount(by: ClipboardSettings()) == 0)
            #expect(try await ClipStore(file: file).count() == (clears ? 0 : 2))
            next.stop()
        }
    }

    @Test func returnCanCopyInsteadOfPaste() async throws {
        let (_, model) = try await filled(["a"])
        var commands: [HistoryModel.Command] = []
        model.onCommand = { commands.append($0) }
        model.returnPastes = false
        model.use()
        #expect(commands == [.use([model.clips[0]], pastes: false, plain: false)])
    }

    @Test func theMenuShowsWhatIsPossibleNow() throws {
        let settings = ConfigStore(file: newFile())
        let pad = PadModel(store: settings)
        let history = HistoryController(
            settings: settings, store: ClipStore(file: newFile()), runner: Runner(),
            pasteboard: .withUniqueName(), screenshots: noScreenshots)
        var padStates: [Bool] = []
        let item = StatusItem(
            model: pad, history: history, tools: ToolHost(settings: settings),
            actions: StatusItem.Actions(
                setPadEnabled: { padStates.append($0) }, allowAccess: {}, retry: {}, openSettings: {}))
        func titles() -> [String] { item.makeMenu().items.filter { !$0.isSeparatorItem }.map(\.title) }
        let usual = [Strings.trackpadPad, Strings.settingsMenu, Strings.quit]
        #expect(Array(titles().dropFirst()) == usual)
        settings.edit { $0.settings.clipboard.isOn = true }
        #expect(Array(titles().dropFirst()) == [Strings.historyPause, Strings.historySkipNext] + usual)
        settings.edit { $0.settings.clipboard.isPaused = true }
        #expect(Array(titles().dropFirst()) == [Strings.historyResume] + usual)
        pad.problem = .needsPermission
        #expect(titles()[1].hasPrefix(Strings.allowAccess))
        let menu = item.makeMenu()
        let toggle = try #require(menu.items.first { $0.title == Strings.trackpadPad })
        #expect(toggle.state == .on)
        menu.performActionForItem(at: menu.index(of: toggle))
        #expect(padStates == [false])
        history.stop()
    }

    @Test func theIconTellsTheState() {
        let pad = PadModel(store: ConfigStore(file: newFile()))
        var symbols = [
            StatusItem.symbol(for: pad, isPaused: false), StatusItem.symbol(for: pad, isPaused: true),
        ]
        pad.problem = .action(.notFound, zone: "Mail")
        for icon in MenuIcon.allCases {
            pad.store.edit { $0.settings.menuIcon = icon }
            pad.isPadVisible = true
            symbols.append(StatusItem.symbol(for: pad, isPaused: false))
            pad.isPadVisible = false
            symbols.append(StatusItem.symbol(for: pad, isPaused: false))
        }
        pad.store.edit { $0.settings.menuIcon = .grid }
        #expect(StatusItem.symbol(for: pad, isPaused: false) == symbols[0])
        pad.problem = .needsPermission
        symbols.append(StatusItem.symbol(for: pad, isPaused: true))
        // Two for each icon, one for pause and one for a problem.
        #expect(Set(symbols).count == 2 * MenuIcon.allCases.count + 2)
        for symbol in symbols {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil)
        }
    }

    @Test func theWindowOpensUnderTheIcon() {
        let area = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let size = Theme.Size.historyWindow
        let room = Theme.Size.shadowRoom
        let middle = HistoryPanel.origin(
            for: size, area: area, icon: CGRect(x: 700, y: 875, width: 24, height: 25))
        #expect(middle.x == 712 - size.width / 2)
        #expect(middle.y + size.height - room == 875 - Theme.Space.small)
        let corner = HistoryPanel.origin(
            for: size, area: area, icon: CGRect(x: 1410, y: 875, width: 24, height: 25))
        #expect(corner.x + size.width - room == 1440 - Theme.Space.small)
    }

    @Test func theWindowStaysOnTheScreen() {
        let area = CGRect(x: 100, y: 50, width: 1440, height: 850)
        let origin = HistoryPanel.origin(for: Theme.Size.historyWindow, area: area)
        #expect(origin.x == 100 + (1440 - Theme.Size.historyWindow.width) / 2)
        #expect(origin.y >= area.minY - Theme.Size.shadowRoom)
        let small = HistoryPanel.origin(
            for: Theme.Size.historyWindow, area: CGRect(x: 0, y: 0, width: 1024, height: 640))
        #expect(small.y == -Theme.Size.shadowRoom)
    }
}
