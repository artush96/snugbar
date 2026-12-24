import AppKit
import Testing
import ZonePadCore

@testable import ZonePad

private func newFile() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "zonepad-\(UUID())/Clipboard/history.sqlite")
}

private func clip(_ text: String) -> NewClip {
    NewClip(text: text, parts: ["public.utf8-plain-text": Data(text.utf8)])
}

struct ClipStoreTests {
    private func titles(_ store: ClipStore, _ query: String = "", count: Int = 1000) async throws -> [String]
    {
        try await store.clips(matching: query, count: count).map(\.title)
    }

    @Test func newestComesFirstAndNothingAppearsTwice() async throws {
        let store = ClipStore(file: newFile())
        for text in ["one", "two", "three", "one"] { try await store.add(clip(text), limit: 100) }
        #expect(try await titles(store) == ["one", "three", "two"])
        let last = try #require(try await store.clips(matching: "two", count: 1).first)
        try await store.moveToTop(last.id)
        #expect(try await titles(store) == ["two", "one", "three"])
    }

    @Test func theLimitRemovesTheOldest() async throws {
        let store = ClipStore(file: newFile())
        for number in 1...60 { try await store.add(clip("copy \(number)"), limit: 50) }
        #expect(try await store.count() == 50)
        #expect(try await titles(store).last == "copy 11")
        try await store.trim(to: 3)
        #expect(try await titles(store) == ["copy 60", "copy 59", "copy 58"])
        for number in 1...200 {
            try await store.add(clip("more \(number)"), limit: ClipboardSettings.unlimited)
        }
        #expect(try await store.count() == 203)
    }

    @Test func searchNeedsEveryWordInAnyOrder() async throws {
        let store = ClipStore(file: newFile())
        for text in ["Meet at the Café on Friday", "Friday invoice", "100% _done_", "Բարեւ աշխարհ"] {
            try await store.add(clip(text), limit: 100)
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
        try await ClipStore(file: file).add(NewClip(text: "a\u{0}b", parts: parts), limit: 100)
        // A second store is what happens after quitting and opening again.
        let store = ClipStore(file: file)
        let saved = try #require(try await store.clips(matching: "", count: 1).first)
        #expect(try await store.parts(of: saved.id) == parts)
    }

    @Test func clearingLeavesNoTraceInTheFile() async throws {
        let file = newFile()
        let store = ClipStore(file: file)
        try await store.add(clip("find-this-secret-text"), limit: 100)
        #expect(try Data(contentsOf: file).contains(Data("find-this-secret-text".utf8)))
        try await store.clear()
        #expect(try await store.count() == 0)
        #expect(try !Data(contentsOf: file).contains(Data("find-this-secret-text".utf8)))
    }

    @Test func aCopyRemovedByTheLimitIsErased() async throws {
        let file = newFile()
        let store = ClipStore(file: file)
        try await store.add(clip("find-this-secret-text"), limit: 1)
        try await store.add(clip("newer"), limit: 1)
        #expect(try !Data(contentsOf: file).contains(Data("find-this-secret-text".utf8)))
    }

    @Test func onlyThisUserCanReadTheFile() async throws {
        let file = newFile()
        try await ClipStore(file: file).add(clip("one"), limit: 100)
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
        try await store.add(clip("after"), limit: 100)
        #expect(try await titles(store) == ["after"])
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        #expect(names.contains { $0.hasPrefix("history-unreadable-") })
    }

    @Test func aFileFromANewerVersionIsNotTouched() async throws {
        let file = newFile()
        try await ClipStore(file: file).add(clip("one"), limit: 100)
        try Database(file: file).run("PRAGMA user_version = 99")
        let before = try Data(contentsOf: file)
        await #expect(throws: ClipStore.Failure.self) { try await ClipStore(file: file).count() }
        #expect(try Data(contentsOf: file) == before)
    }

    /// Prints how long an unlimited history takes. Run with ZONEPAD_BENCH=1.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ZONEPAD_BENCH"] != nil))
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
        let adding = try await clock.measure { try await store.add(clip("new"), limit: 0) }
        print("BENCH add \(adding)")
    }
}

@MainActor
struct ClipboardWatcherTests {
    private let pasteboard = NSPasteboard.withUniqueName()

    private func copies(_ write: (NSPasteboard) -> Void) -> [NewClip] {
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        var found: [NewClip] = []
        watcher.onCopy = { found.append($0) }
        watcher.skipCurrent()
        pasteboard.clearContents()
        write(pasteboard)
        watcher.check()
        watcher.check()
        return found
    }

    @Test func aCopyIsReportedOnceWithItsFormats() {
        let found = copies {
            $0.setString("Hello", forType: .string)
            $0.setData(Data("<b>Hello</b>".utf8), forType: .html)
        }
        #expect(found.count == 1)
        #expect(found.first?.text == "Hello")
        #expect(found.first?.parts.count == 2)
    }

    @Test func secretsFilesAndEmptyTextAreSkipped() {
        #expect(
            copies {
                $0.setString("password", forType: .string)
                $0.setString("", forType: .init("org.nspasteboard.ConcealedType"))
            }.isEmpty)
        #expect(copies { $0.setString(" \n ", forType: .string) }.isEmpty)
        #expect(copies { $0.writeObjects([URL(filePath: "/tmp/a.txt") as NSURL]) }.isEmpty)
        #expect(copies { $0.setData(Data([1]), forType: .png) }.isEmpty)
    }

    @Test func skippingLeavesOutOneCopyOnly() {
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        var found: [String] = []
        watcher.onCopy = { found.append($0.text) }
        watcher.skipsNext = true
        for text in ["one", "two"] {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            watcher.check()
        }
        #expect(found == ["two"])
    }

    @Test func whatIsAlreadyThereIsNotSaved() {
        pasteboard.clearContents()
        pasteboard.setString("before", forType: .string)
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        var count = 0
        watcher.onCopy = { _ in count += 1 }
        watcher.start()
        watcher.check()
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

    private func filled(_ texts: [String]) async throws -> (ClipStore, HistoryModel) {
        let store = ClipStore(file: newFile())
        for text in texts { try await store.add(clip(text), limit: 0) }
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
        #expect(commands == [.use(model.clips[1], pastes: false)])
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
            settings: settings, store: store, runner: runner, pasteboard: pasteboard)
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
        #expect(await history.removedCount(byLimit: 1) == 1)
        #expect(await history.removedCount(byLimit: ClipboardSettings.unlimited) == 0)
        history.stop()
    }

    @Test func nothingIsSavedWhilePaused() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        let settings = ConfigStore(file: newFile())
        settings.edit { $0.settings.clipboard.isOn = true }
        let store = ClipStore(file: newFile())
        let history = HistoryController(
            settings: settings, store: store, runner: Runner(), pasteboard: pasteboard)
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

    @Test func theMenuShowsWhatIsPossibleNow() throws {
        let settings = ConfigStore(file: newFile())
        let pad = PadModel(store: settings)
        let history = HistoryController(
            settings: settings, store: ClipStore(file: newFile()), runner: Runner(),
            pasteboard: .withUniqueName())
        var padStates: [Bool] = []
        let item = StatusItem(
            model: pad, history: history,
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
        #expect(StatusItem.symbol(for: pad, isPaused: false) == symbols[0])
        pad.problem = .needsPermission
        symbols.append(StatusItem.symbol(for: pad, isPaused: true))
        #expect(Set(symbols).count == 3)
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
