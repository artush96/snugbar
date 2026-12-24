import AppKit
import Carbon.HIToolbox
import SnugbarCore
import Testing

@testable import Snugbar

private let everything = ClipLimits(count: 0)

private func text(_ text: String) -> NewClip {
    .text(
        text, parts: ["public.utf8-plain-text": Data(text.utf8), "public.html": Data("<b>\(text)</b>".utf8)])
}

private func newFile() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "snugbar-\(UUID())/Clipboard/history.sqlite")
}

private func smallPicture() throws -> Data {
    let image = try #require(
        NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 9, pixelsHigh: 7, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    return try #require(image.representation(using: .png, properties: [:]))
}

struct PinAndDeleteTests {
    private func filled(_ clips: [NewClip]) async throws -> (ClipStore, URL) {
        let file = newFile()
        let store = ClipStore(file: file)
        for clip in clips { try await store.add(clip, limits: everything) }
        return (store, file)
    }

    private func ids(_ store: ClipStore, _ titles: String...) async throws -> [Int] {
        let clips = try await store.clips(matching: "", count: 100)
        return titles.compactMap { title in clips.first { $0.title == title }?.id }
    }

    private func titles(
        _ store: ClipStore, _ query: String = "", _ filter: HistoryFilter = .all
    ) async throws -> [String] {
        try await store.clips(matching: query, filter: filter, count: 100).map(\.title)
    }

    @Test func pinnedCopiesOutliveEveryLimit() async throws {
        let (store, file) = try await filled([text("pin"), .image(try smallPicture()), text("a"), text("b")])
        let picture = try #require(try await store.clips(matching: "", filter: .images, count: 1).first)
        try await store.setPinned(try await ids(store, "pin") + [picture.id], true)
        try Database(file: file).run("UPDATE item SET copied_at = 0 WHERE pinned = 1")
        let strict = ClipLimits(count: 1, space: 1, age: 3600)
        #expect(try await store.removedCount(by: strict) == 1)
        try await store.trim(to: strict)
        #expect(try await titles(store) == ["pin", picture.title, "b"])
        #expect(try await titles(store, "", .pinned) == ["pin", picture.title])
        try await store.clear(keepsPins: true)
        #expect(try await titles(store) == ["pin", picture.title])
        try await store.clear()
        #expect(try await store.count() == 0)
        #expect(!ClipFiles.exists(try #require(picture.source)))
    }

    @Test func pinsComeFirstAndKeepTheirOrder() async throws {
        let (store, file) = try await filled([text("a"), text("b"), text("c"), text("d")])
        for title in ["b", "a", "c"] { try await store.setPinned(try await ids(store, title), true) }
        #expect(try await titles(store) == ["b", "a", "c", "d"])
        try await store.setPinOrder(try await ids(store, "c", "b", "a"))
        #expect(try await titles(store) == ["c", "b", "a", "d"])
        // Using a pin doesn't move it, but it is now the newest copy.
        try await store.moveToTop(try await ids(store, "a"))
        #expect(try await titles(store) == ["c", "b", "a", "d"])
        let recent = try await store.clips(matching: "", pinsFirst: false, count: 9)
        #expect(recent.map(\.title) == ["a", "d", "c", "b"])
        #expect(recent[0].recency > recent[1].recency)
        // Only two of three are in view, for example during a search.
        try await store.setPinOrder(try await ids(store, "a", "c"))
        #expect(try await titles(store) == ["a", "b", "c", "d"])
        try await store.setPinned(try await ids(store, "a"), false)
        #expect(try await titles(store) == ["b", "c", "a", "d"])

        // Pins from the version before keep the order they had.
        let old = try Database(file: file)
        try old.run("DROP INDEX item_order")
        for column in ["pin_order", "app", "app_name", "made_at"] {
            try old.run("ALTER TABLE item DROP COLUMN \(column)")
        }
        try old.run("PRAGMA user_version = 4")
        let next = ClipStore(file: file)
        #expect(try await titles(next) == ["c", "b", "a", "d"])
    }

    @Test func appsAndScriptsAreNotStarted() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "snugbar-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, runs) in [
            ("a.command", true), ("b.sh", true), ("c.png", false), ("d.pdf", false), ("e", false),
        ] {
            let file = folder.appending(path: name)
            try Data("x".utf8).write(to: file)
            #expect(ClipFiles.runsCode(file) == runs, "\(name)")
        }
        #expect(ClipFiles.runsCode(URL(filePath: "/System/Applications/Notes.app")))
        #expect(ClipFiles.runsCode(URL(filePath: "/bin/ls")))
    }

    @Test func aStoredPictureGetsANameOtherAppsUnderstand() throws {
        let picture = try smallPicture()
        let file = try #require(ClipFiles.exportForOpening(picture, name: "Image 9 × 7"))
        #expect(file.lastPathComponent == "Image 9 × 7.png")
        #expect(try Data(contentsOf: file) == picture)
        #expect(ClipFiles.exportForOpening(Data([1, 2]), name: "x") == nil)
    }

    @Test func aNameIsFoundAndStaysWhenTheTextIsCopiedAgain() async throws {
        let (store, _) = try await filled([text("BE71 0961"), text("other")])
        let id = try #require(try await ids(store, "BE71 0961").first)
        try await store.setPinned([id], true)
        try await store.setName(id, "Bank Café")
        try await store.add(text("BE71 0961"), limits: everything)
        let found = try await store.clips(matching: "cafe be71", count: 9)
        #expect(found.map(\.name) == ["Bank Café"])
        #expect(found.first?.isPinned == true)
        try await store.setPinned([id], false)
        #expect(try await titles(store, "cafe").isEmpty)
    }

    @Test func deletingCanBeUndoneUntilItIsFinal() async throws {
        let (store, file) = try await filled([.image(try smallPicture()), text("a"), text("b")])
        let picture = try #require(try await store.clips(matching: "", filter: .images, count: 1).first)
        try await store.setDeleted([picture.id] + ids(store, "a"), true)
        #expect(try await titles(store) == ["b"])
        #expect(try await store.count() == 1)
        #expect(try await store.usedSpace() == 0)
        try await store.setDeleted([picture.id], false)
        #expect(try await titles(store) == ["b", picture.title])
        // Copying it again also brings it back.
        try await store.add(text("a"), limits: everything)
        #expect(try await titles(store).first == "a")
        try await store.setDeleted([picture.id], true)
        try await store.purge()
        try await store.setDeleted([picture.id], false)
        #expect(try await titles(store) == ["a", "b"])
        #expect(!ClipFiles.exists(try #require(picture.source)))
        // Snugbar ended before the deletion was final: it is not there at the next start.
        try await store.setDeleted(try await ids(store, "a"), true)
        let next = ClipStore(file: file)
        #expect(try await titles(next) == ["b"])
        #expect(try Database(file: file).query("SELECT COUNT(*) FROM item") { $0.int(0) } == [1])
    }

    @Test func clearingTheLastHourKeepsOlderAndPinnedCopies() async throws {
        let (store, file) = try await filled([text("old"), text("pinned"), text("new")])
        try Database(file: file).run(
            "UPDATE item SET copied_at = copied_at - 7200, made_at = made_at - 7200 WHERE title = 'old'")
        try await store.setPinned(try await ids(store, "pinned"), true)
        let hourAgo = Date.now - 3600
        #expect(try await store.clearedCount(since: hourAgo, keepsPins: true) == 1)
        try await store.clear(since: hourAgo, keepsPins: true)
        #expect(try await titles(store) == ["pinned", "old"])
        #expect(try await store.clearedCount(since: nil, keepsPins: false) == 2)
    }

    @Test func everyFilterShowsItsKind() async throws {
        let (store, _) = try await filled([
            text("words"), text("#ff0000"), text("https://example.com"), text("a@example.com"),
            .image(try smallPicture()), .files([URL(filePath: "/tmp/shot.png")]),
            .files([URL(filePath: "/tmp/clip.mov")]), .files([URL(filePath: "/tmp/a.pdf")]),
        ])
        #expect(try await titles(store, "", .text) == ["#ff0000", "words"])
        #expect(try await titles(store, "", .links) == ["a@example.com", "https://example.com"])
        #expect(try await titles(store, "", .images).count == 2)
        #expect(try await titles(store, "", .videos) == ["clip.mov"])
        #expect(try await titles(store, "", .files) == ["a.pdf"])
        #expect(try await titles(store, "example", .links).count == 2)
        #expect(try await titles(store, "example", .text).isEmpty)
    }

    @Test func aHistoryFromTheVersionBeforeGetsItsTypes() async throws {
        let (store, file) = try await filled([
            text("https://example.com"), .files([URL(filePath: "/tmp/clip.mov")]), .image(try smallPicture()),
        ])
        _ = store
        let old = try Database(file: file)
        for index in ["item_stored", "item_unread", "item_order"] { try old.run("DROP INDEX \(index)") }
        for column in [
            "type", "name", "name_search", "pinned", "deleted", "words", "words_search", "words_read",
            "pin_order", "app", "app_name", "made_at",
        ] {
            try old.run("ALTER TABLE item DROP COLUMN \(column)")
        }
        try old.run("PRAGMA user_version = 2")
        let next = ClipStore(file: file)
        #expect(try await next.clips(matching: "", count: 9).map(\.type) == [.image, .video, .link])
        #expect(try await next.clips(matching: "", count: 9).allSatisfy { !$0.isPinned && $0.name.isEmpty })
    }
}

@MainActor
struct HistoryActionsTests {
    private let store = ClipStore(file: newFile())

    private func model(_ clips: [NewClip]) async throws -> HistoryModel {
        for clip in clips { try await store.add(clip, limits: everything) }
        let model = HistoryModel(store: store)
        await model.load()
        return model
    }

    private func waitUntil(_ isDone: () -> Bool) async throws {
        for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(isDone())
    }

    private func press(_ key: Int, _ flags: NSEvent.ModifierFlags = [], in model: HistoryModel) throws {
        let window = HistoryPanel.KeyWindow(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        window.model = model
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false,
                keyCode: UInt16(key)))
        window.sendEvent(event)
    }

    @Test func rowsAreChosenTogetherWithTheKeyboard() async throws {
        let model = try await model([text("a"), text("b"), text("c"), text("d")])
        try press(kVK_DownArrow, .shift, in: model)
        try press(kVK_DownArrow, .shift, in: model)
        #expect(model.targets.map(\.title) == ["d", "c", "b"])
        try press(kVK_UpArrow, .shift, in: model)
        #expect(model.targets.map(\.title) == ["d", "c"])
        try press(kVK_Escape, in: model)
        #expect(model.targets.map(\.title) == ["c"])
        model.toggle(model.clips[3])
        model.toggle(model.clips[0])
        #expect(model.targets.map(\.title) == ["a", "d"])
        try press(kVK_DownArrow, in: model)
        #expect(model.targets.map(\.title) == ["c"])
        model.extend(to: model.clips[3])
        #expect(model.targets.map(\.title) == ["c", "b", "a"])
    }

    @Test func everyKeyDoesItsAction() async throws {
        let model = try await model([text("a"), text("https://example.com")])
        var commands: [HistoryModel.Command] = []
        model.onCommand = { commands.append($0) }
        let (link, a) = (model.clips[0], model.clips[1])
        try press(kVK_Return, in: model)
        try press(kVK_Return, .command, in: model)
        try press(kVK_Return, .shift, in: model)
        try press(kVK_ANSI_2, .command, in: model)
        try press(kVK_ANSI_9, .command, in: model)
        try press(kVK_UpArrow, in: model)
        try press(kVK_ANSI_O, .command, in: model)
        try press(kVK_ANSI_Comma, .command, in: model)
        #expect(
            commands == [
                .use([link], pastes: true, plain: false), .use([link], pastes: false, plain: false),
                .use([link], pastes: true, plain: true), .use([a], pastes: true, plain: false), .open(link),
                .openSettings,
            ])
        try press(kVK_Tab, in: model)
        #expect(model.filter == .pinned)
        try press(kVK_Tab, .shift, in: model)
        #expect(model.filter == .all)
        try await waitUntil { model.selected != nil }

        try press(kVK_ANSI_N, .command, in: model)
        #expect(model.naming == nil)
        try press(kVK_ANSI_P, .command, in: model)
        try await waitUntil { model.selected?.isPinned == true }
        try press(kVK_ANSI_N, .command, in: model)
        #expect(model.naming == link.id)
        model.name = "  My   site "
        try press(kVK_Return, in: model)
        try await waitUntil { model.selected?.name == "My site" }

        try press(kVK_Delete, .command, in: model)
        #expect(model.clips == [a])
        #expect(model.selected == a)
        try press(kVK_ANSI_Z, .command, in: model)
        try await waitUntil { model.clips.count == 2 }
        #expect(model.selected?.name == "My site")
        try press(kVK_Delete, .command, in: model)
        await model.finishChanges()
        #expect(!model.canUndo)
        #expect(try await store.count() == 1)
    }

    @Test func arrowsChangeTheFilterAndPins() async throws {
        let model = try await model([text("a"), text("b"), text("c")])
        try press(kVK_RightArrow, in: model)
        #expect(model.filter == .pinned)
        try press(kVK_LeftArrow, in: model)
        #expect(model.filter == .all)
        try press(kVK_LeftArrow, .shift, in: model)
        #expect(model.filter == .all)
        try await waitUntil { model.clips.count == 3 }

        for title in ["a", "b"] {
            model.point(at: try #require(model.clips.first { $0.title == title }))
            model.togglePin()
            try await waitUntil { model.clips.first { $0.title == title }?.isPinned == true }
        }
        #expect(model.clips.map(\.title) == ["a", "b", "c"])
        #expect(model.pinCount == 2)
        try press(kVK_UpArrow, .option, in: model)
        #expect(model.clips.map(\.title) == ["b", "a", "c"])
        try press(kVK_UpArrow, .option, in: model)
        #expect(model.clips.map(\.title) == ["b", "a", "c"])
        await model.finishChanges()
        #expect(model.clips.map(\.title) == ["b", "a", "c"])
        // An ordinary copy can't be moved among the pins.
        try press(kVK_DownArrow, in: model)
        try press(kVK_DownArrow, in: model)
        try press(kVK_UpArrow, .option, in: model)
        #expect(model.clips.map(\.title) == ["b", "a", "c"])
        // A fresh window starts at the last copy, not at the first pin.
        model.reset()
        await model.load()
        #expect(model.selected?.title == "c")
    }

    @Test func theMenuOffersWhatFits() async throws {
        let model = try await model([.files([URL(filePath: "/tmp/a.pdf")]), text("a@example.com"), text("a")])
        func titles() -> [String] {
            HistoryMenu.make(for: model).items.filter { !$0.isSeparatorItem }.map(\.title)
        }
        #expect(titles() == ["Paste", "Copy", "Without formatting", "Pin", "Delete"])
        model.move(by: 1)
        #expect(titles() == ["Paste", "Copy", "Without formatting", "Write email", "Pin", "Delete"])
        model.move(by: 1)
        #expect(titles() == ["Paste", "Copy", "Open", "Show in Finder", "Pin", "Delete"])
        model.extend(by: -1)
        #expect(titles() == ["Paste 2 in order", "Copy 2", "Without formatting", "Pin", "Delete 2"])
        model.canPaste = false
        #expect(titles().first == "Copy 2")
        model.togglePin()
        try await waitUntil { model.clips.count(where: \.isPinned) == 2 }
        #expect(titles().contains("Unpin"))
        model.delete()
        #expect(titles() == ["Copy", "Without formatting", "Pin", "Delete", "Undo delete"])
    }

    private final class PastingRunner: ActionRunning {
        let pasteboard: NSPasteboard
        var pasted: [String] = []

        init(_ pasteboard: NSPasteboard) { self.pasteboard = pasteboard }

        func run(_ action: ZoneAction) async throws(ActionFailure) {
            let kind =
                pasteboard.availableType(from: [.fileURL, .png, .html, .string])?.rawValue ?? "nothing"
            pasted.append("\(kind) \(pasteboard.string(forType: .string) ?? "")")
        }
    }

    private func history(_ pasteboard: NSPasteboard, _ runner: PastingRunner) -> HistoryController {
        let empty = FileManager.default.temporaryDirectory.appending(path: "snugbar-none")
        return HistoryController(
            settings: ConfigStore(file: newFile()), store: store, runner: runner, pasteboard: pasteboard,
            screenshots: ScreenshotWatcher { empty })
    }

    @Test func severalCopiesArePastedInTheirOrder() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        let runner = PastingRunner(pasteboard)
        let history = history(pasteboard, runner)
        let file = newFile()
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1]).write(to: file)
        for clip in [text("one"), text("two"), .image(try smallPicture()), .files([file]), text("three")] {
            try await store.add(clip, limits: everything)
        }
        let model = history.model
        await model.load()
        model.canPaste = true
        for index in [4, 3, 2, 1, 0] { model.toggle(model.clips[index]) }
        model.use()
        try await waitUntil { runner.pasted.count == 4 }
        #expect(runner.pasted[0] == "public.utf8-plain-text one\ntwo")
        #expect(runner.pasted[1].hasPrefix("public.png"))
        #expect(runner.pasted[2].hasPrefix("public.file-url"))
        #expect(runner.pasted[3] == "public.html three")

        // Without formatting, and only on the clipboard.
        await model.load()
        model.use(model.clips.first { $0.title == "three" }, pastes: false, plain: true)
        try await waitUntil { pasteboard.string(forType: .html) == nil }
        #expect(pasteboard.string(forType: .string) == "three")
        #expect(runner.pasted.count == 4)
    }

    @Test func somethingCopiedDuringALongPasteIsKept() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        let runner = PastingRunner(pasteboard)
        let history = history(pasteboard, runner)
        for clip in [text("one"), .image(try smallPicture())] {
            try await store.add(clip, limits: everything)
        }
        await history.model.load()
        history.model.canPaste = true
        history.model.extend(by: 1)
        history.model.use()
        try await waitUntil { runner.pasted.count == 1 }
        pasteboard.clearContents()
        pasteboard.setString("mine", forType: .string)
        try await Task.sleep(for: .milliseconds(700))
        #expect(runner.pasted.count == 1)
        #expect(pasteboard.string(forType: .string) == "mine")
    }

    @Test func buttonsOnTheTrackpadPasteWhatTheyShow() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        let runner = PastingRunner(pasteboard)
        let settings = ConfigStore(file: newFile())
        settings.edit { $0.settings.clipboard.isOn = true }
        let empty = FileManager.default.temporaryDirectory.appending(path: "snugbar-none")
        let history = HistoryController(
            settings: settings, store: store, runner: runner, pasteboard: pasteboard,
            screenshots: ScreenshotWatcher { empty })
        #expect(await history.recentCopies()?.isEmpty == true)
        for clip in [text("one"), text("two")] { try await store.add(clip, limits: everything) }
        history.offeredCopies = await history.recentCopies()
        #expect(history.offeredCopies?.map(\.title) == ["two", "one"])

        // Something new arrives while the key is held. The button still pastes what it shows.
        try await store.add(text("three"), limits: everything)
        let pad = ActionRunner(copies: history)
        try await pad.run(.pasteCopy(2))
        #expect(runner.pasted == ["public.html one"])
        history.offeredCopies = nil
        try await pad.run(.pasteCopy(1))
        #expect(runner.pasted.last == "public.html three")
        // Pasting from a button doesn't change the order.
        #expect(await history.recentCopies()?.map(\.title) == ["three", "two", "one"])
        await #expect(throws: ActionFailure.notFound) { try await pad.run(.pasteCopy(4)) }
        #expect(runner.pasted.count == 2)
        history.stop()
    }

    @Test func theShortcutIsTakenAndGivenBack() {
        let first = HotKey()
        let shortcut = Shortcut(keyCode: UInt16(kVK_F19), modifiers: [.command, .shift, .option, .control])
        #expect(first.set(shortcut))
        #expect(first.set(shortcut))
        #expect(!first.set(Shortcut(keyCode: UInt16(kVK_ANSI_A), modifiers: [])))
        #expect(first.set(nil))
        first.stop()
    }
}
