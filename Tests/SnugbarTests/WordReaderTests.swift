import AppKit
import SnugbarCore
import Testing

@testable import Snugbar

private let everything = ClipLimits(count: 0)

private func newFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "snugbar-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

/// A picture with text on it.
private func picture(_ text: String) throws -> Data {
    let image = try #require(
        NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 240, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: 900, height: 240).fill()
    (text as NSString).draw(
        in: NSRect(x: 30, y: 20, width: 840, height: 200),
        withAttributes: [.font: NSFont.systemFont(ofSize: 48), .foregroundColor: NSColor.black])
    NSGraphicsContext.restoreGraphicsState()
    return try #require(image.representation(using: .png, properties: [:]))
}

@MainActor
struct WordReaderTests {
    /// macOS prepares its model for about 40 s when a program reads its first picture.
    private func waitUntil(_ isDone: () async throws -> Bool) async throws {
        for _ in 0..<5000 {
            if try await isDone() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("This took too long")
    }

    @Test func aPictureIsFoundByItsWordsAndTheyCanBeCopied() async throws {
        let folder = try newFolder()
        let store = ClipStore(file: folder.appending(path: "Clipboard/history.sqlite"))
        let linked = folder.appending(path: "Shot.png")
        try picture("Meeting with the gardener").write(to: linked)
        let settings = ConfigStore(file: folder.appending(path: "settings.json"))
        settings.edit { $0.settings.clipboard.isOn = true }
        let pasteboard = NSPasteboard.withUniqueName()
        final class Runner: ActionRunning {
            func run(_ action: ZoneAction) async throws(ActionFailure) {}
        }
        // One picture waits from before, the other is copied now.
        try await store.add(.image(try picture("Invoice 4242\nCafé Orange")), limits: everything)
        let empty = folder.appending(path: "none")
        let history = HistoryController(
            settings: settings, store: store, runner: Runner(), pasteboard: pasteboard,
            screenshots: ScreenshotWatcher { empty })
        pasteboard.clearContents()
        pasteboard.writeObjects([linked as NSURL])

        try await waitUntil {
            try await store.clips(matching: "GARDENER", count: 9).map(\.title) == ["Shot.png"]
        }
        try await waitUntil { try await !store.clips(matching: "cafe invoice", count: 9).isEmpty }
        let found = try #require(try await store.clips(matching: "4242", count: 9).first)
        #expect(found.hasWords)
        #expect(found.excerpt.contains("4242"))
        #expect(!found.excerpt.contains("\n"))
        #expect(try await store.clips(matching: "", count: 9).allSatisfy { $0.excerpt.isEmpty })

        await history.model.load()
        history.model.point(at: found)
        #expect(HistoryMenu.make(for: history.model).items.contains { $0.title == Strings.historyCopyWords })
        history.model.copyWords()
        try await waitUntil { pasteboard.string(forType: .string)?.contains("Invoice 4242") == true }
        try await waitUntil { try await store.clips(matching: "invoice", filter: .text, count: 9).count == 1 }

        settings.edit { $0.settings.clipboard.readsWords = false }
        try await waitUntil { try await store.clips(matching: "gardener", count: 9).isEmpty }
        #expect(try await store.words(of: found.id).isEmpty)
        settings.edit { $0.settings.clipboard.readsWords = true }
        try await waitUntil { try await !store.clips(matching: "gardener", count: 9).isEmpty }
        await history.finish()
    }

    @Test func aPictureIsTakenOnceAndAgainWhenItsFileIsCopiedAgain() async throws {
        let folder = try newFolder()
        let store = ClipStore(file: folder.appending(path: "Clipboard/history.sqlite"))
        let files = ["a.png", "b.txt", "c.jpg"].map { URL(filePath: "/tmp/\($0)") }
        try await store.add(.files([URL(filePath: "/tmp/text.txt")]), limits: everything)
        try await store.add(.files(files), limits: everything)
        let taken = try #require(try await store.takeUnread())
        #expect(taken.pictures.map(\.lastPathComponent) == ["a.png", "c.jpg"])
        #expect(try await store.takeUnread() == nil)
        try await store.add(.files(files), limits: everything)
        #expect(try await store.takeUnread()?.id == taken.id)
        try await store.setUnread(taken.id)
        try await store.setDeleted([taken.id], true)
        #expect(try await store.takeUnread() == nil)
    }

    @Test func aBrokenOrMissingPictureIsSkipped() async throws {
        let folder = try newFolder()
        let store = ClipStore(file: folder.appending(path: "Clipboard/history.sqlite"))
        let broken = folder.appending(path: "broken.png")
        try Data("not a picture".utf8).write(to: broken)
        let good = folder.appending(path: "good.png")
        try picture("Readable words").write(to: good)
        for file in [good, broken, folder.appending(path: "missing.png")] {
            try await store.add(.files([file]), limits: everything)
        }
        let reader = WordReader(store: store)
        reader.start()
        try await waitUntil { try await store.clips(matching: "readable", count: 9).count == 1 }
        #expect(try await store.takeUnread() == nil)
        reader.stop()
    }

    @Test func quittingWhileReadingLeavesThePictureForTheNextStart() async throws {
        let folder = try newFolder()
        let store = ClipStore(file: folder.appending(path: "Clipboard/history.sqlite"))
        try await store.add(.image(try picture("Words for later")), limits: everything)
        let reader = WordReader(store: store)
        reader.start()
        try await Task.sleep(for: .milliseconds(20))
        await reader.finish()
        try await Task.sleep(for: .milliseconds(1000))
        #expect(try await store.clips(matching: "later", count: 9).isEmpty)
        #expect(try await store.takeUnread() != nil)
    }
}
