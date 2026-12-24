import AppKit
import SnugbarCore
import SwiftUI
import Testing

@testable import Snugbar

private let everything = ClipLimits(count: 0)
private let safari = ClipSource(id: "com.apple.Safari", name: "Safari")
private let notes = ClipSource(id: "com.apple.Notes", name: "Notes")

private func newFile() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "snugbar-\(UUID())/Clipboard/history.sqlite")
}

private func text(_ text: String) -> NewClip {
    .text(text, parts: ["public.utf8-plain-text": Data(text.utf8)])
}

struct ClipDetailsTests {
    @Test func theAppAndTimeOfTheLastCopyAreKept() async throws {
        let file = newFile()
        let store = ClipStore(file: file)
        try await store.add(text("a"), from: notes, limits: everything)
        try await store.add(text("a"), from: safari, limits: everything)
        try await store.add(.files([URL(filePath: "/tmp/b.txt")]), from: .screenshot, limits: everything)
        try Database(file: file).run("UPDATE item SET made_at = 1000, copied_at = 1000")
        let old = try await store.clips(matching: "", count: 10)
        #expect(old.map(\.origin) == [.screenshot, safari])
        // Pasting counts as use, but it isn't a new copy.
        try await store.moveToTop(old.map(\.id))
        try await store.setUsed(old.map(\.id))
        let used = try await store.clips(matching: "", count: 10)
        #expect(used.allSatisfy { $0.madeAt == Date(timeIntervalSince1970: 1000) && $0.isTimeExact })
        try await store.add(text("a"), from: notes, limits: everything)
        let again = try #require(try await store.clips(matching: "a", count: 1).first)
        #expect(again.origin == notes)
        #expect(abs(again.madeAt.timeIntervalSinceNow) < 5)
    }

    @Test func aStoredPictureCopiedAgainGetsItsNewApp() async throws {
        let store = ClipStore(file: newFile())
        let picture = try picture(20, 10)
        try await store.add(.image(picture), from: notes, limits: everything)
        try await store.add(.image(picture), from: safari, limits: everything)
        let clips = try await store.clips(matching: "", count: 10)
        #expect(clips.map(\.origin) == [safari])
        #expect(try await store.details(of: clips[0].id) == .picture(try #require(clips[0].source)))
    }

    @Test func copiesFromTheVersionBeforeSayThatTheirTimeIsNotExact() async throws {
        let file = newFile()
        try await ClipStore(file: file).add(text("old"), from: safari, limits: everything)
        let database = try Database(file: file)
        for column in ["app", "app_name", "made_at"] {
            try database.run("ALTER TABLE item DROP COLUMN \(column)")
        }
        try database.run("UPDATE item SET copied_at = 5000")
        try database.run("PRAGMA user_version = 5")
        let clip = try #require(try await ClipStore(file: file).clips(matching: "", count: 1).first)
        #expect(clip.title == "old" && clip.origin == .unknown && !clip.isTimeExact)
        #expect(clip.madeAt == Date(timeIntervalSince1970: 5000))
    }

    @Test func theWholeTextIsRead() async throws {
        let store = ClipStore(file: newFile())
        let long = (1...40_000).map { "Line \($0)" }.joined(separator: "\n")
        try await store.add(text(long), limits: everything)
        let id = try #require(try await store.clips(matching: "", count: 1).first).id
        #expect(try await store.details(of: id) == .text(shown: long, count: long.count))
        #expect(try await store.details(of: id + 1) == nil)
        let files = [URL(filePath: "/tmp/a.txt"), URL(filePath: "/tmp/gone.txt")]
        try await store.add(.files(files), limits: everything)
        let links = try #require(try await store.clips(matching: "", count: 1).first).id
        #expect(try await store.details(of: links) == .files(files))
    }
}

private func picture(_ width: Int, _ height: Int) throws -> Data {
    let image = try #require(
        NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    return try #require(image.representation(using: .png, properties: [:]))
}

@MainActor
@Suite(.serialized)
struct PreviewPanelTests {
    private final class Pointer { var place = CGPoint(x: 400, y: 400) }

    private func opened() async throws -> (PreviewPanel, HistoryModel, Pointer) {
        let store = ClipStore(file: newFile())
        for name in ["one", "two"] { try await store.add(text(name), from: safari, limits: everything) }
        let model = HistoryModel(store: store)
        await model.load()
        let pointer = Pointer()
        let delays = PreviewPanel.Delays(
            opening: .milliseconds(30), changing: .milliseconds(10), closing: .milliseconds(30))
        return (PreviewPanel(model: model, delays: delays) { pointer.place }, model, pointer)
    }

    private func waitUntil(_ isDone: () -> Bool) async throws {
        for _ in 0..<200 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(isDone())
    }

    @Test func restingShowsARowAndLeavingClosesIt() async throws {
        let (panel, model, _) = try await opened()
        let (first, second) = (model.clips[0], model.clips[1])
        panel.point(at: first)
        #expect(!panel.isVisible)
        try await waitUntil { panel.shown == first.id }
        #expect(panel.isVisible)
        panel.leave(first)
        panel.point(at: second)
        try await waitUntil { panel.shown == second.id }
        panel.leave(second)
        try await waitUntil { !panel.isVisible }
    }

    @Test func passingOverARowShowsNothing() async throws {
        let (panel, model, _) = try await opened()
        panel.point(at: model.clips[0])
        panel.leave(model.clips[0])
        try await Task.sleep(for: .milliseconds(100))
        #expect(panel.shown == nil && !panel.isVisible)
    }

    @Test func aRestingPointerIsNoWishToRead() async throws {
        let (panel, model, pointer) = try await opened()
        panel.close()
        panel.point(at: model.clips[0])
        try await Task.sleep(for: .milliseconds(100))
        #expect(panel.shown == nil)
        pointer.place.x += 10
        panel.point(at: model.clips[0])
        try await waitUntil { panel.shown == model.clips[0].id }
        panel.close()
        #expect(!panel.isVisible)
    }

    @Test func theSettingTurnsItOff() async throws {
        let (panel, model, _) = try await opened()
        model.showsPreview = false
        panel.point(at: model.clips[0])
        try await Task.sleep(for: .milliseconds(100))
        #expect(panel.shown == nil)
    }

    @Test func aNewListClosesThePreview() async throws {
        let (_, model, _) = try await opened()
        var changes = 0
        model.onChange = { changes += 1 }
        await model.load()
        #expect(changes == 0)
        model.query = "two"
        try await waitUntil { changes == 1 }
    }

    @Test func itStaysOnTheScreenAndOffThePointer() {
        let area = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let size = CGSize(width: 400, height: 300)
        for x in stride(from: 0.0, through: 1000, by: 50) {
            for y in stride(from: 0.0, through: 800, by: 50) {
                let place = CGPoint(x: x, y: y)
                let frame = PreviewPanel.frame(for: size, pointer: place, area: area)
                #expect(area.contains(frame) && !frame.contains(place))
            }
        }
        // Straight down from the pointer is free for the next rows.
        #expect(PreviewPanel.frame(for: size, pointer: CGPoint(x: 100, y: 700), area: area).minX > 100)
    }

    @Test func theSizeFitsTheCopy() {
        func size(_ text: String) -> CGSize {
            PreviewPanel.size(for: .text(shown: text, count: text.count), picture: nil)
        }
        #expect(size("Hi") == Theme.Size.previewSmallest)
        #expect(Theme.Size.previewRoom <= Theme.Size.previewGap, "The window must not lie under the pointer")
        let some = size(String(repeating: "Some words here. ", count: 30))
        #expect(some.height > Theme.Size.previewSmallest.height)
        #expect(some.height < Theme.Size.previewLargest.height)
        #expect(size(String(repeating: "Some words here. ", count: 3000)) == Theme.Size.previewLargest)
        #expect(size(String(repeating: "a\n", count: 200)).height == Theme.Size.previewLargest.height)
    }

    @Test func aLongTextScrollsToItsEnd() async throws {
        let store = ClipStore(file: newFile())
        try await store.add(
            text((1...3000).map { "Line \($0)" }.joined(separator: "\n")), limits: everything)
        let model = HistoryModel(store: store)
        await model.load()
        let panel = PreviewPanel(model: model, delays: .init(opening: .zero)) { CGPoint(x: 400, y: 400) }
        panel.point(at: model.clips[0])
        try await waitUntil { panel.isVisible }
        func find(_ view: NSView) -> NSTextView? {
            view as? NSTextView ?? view.subviews.lazy.compactMap(find).first
        }
        panel.contentView?.layoutSubtreeIfNeeded()
        let view = try #require(panel.contentView.flatMap(find))
        let scroll = try #require(view.enclosingScrollView)
        #expect(view.frame.height > scroll.contentSize.height)
        view.scrollToEndOfDocument(nil)
        #expect(view.string.hasSuffix("Line 3000"))
        #expect(scroll.contentView.bounds.maxY > 3000 * 13)
        #expect(!(view.window?.canBecomeKey ?? true), "The search field must keep the keyboard")
        panel.close()
    }

    @Test func aLongTextAlwaysStartsAtItsTop() async throws {
        let store = ClipStore(file: newFile())
        let paragraph =
            "Some words that need more than one line in the preview, so the height is a guess at first.\n\n"
        for count in [30, 300, 3000] {
            try await store.add(text(String(repeating: paragraph, count: count)), limits: everything)
        }
        let model = HistoryModel(store: store)
        await model.load()
        func find(_ view: NSView) -> NSScrollView? {
            view as? NSScrollView ?? view.subviews.lazy.compactMap(find).first
        }
        for round in 0..<6 {
            let panel = PreviewPanel(model: model, delays: .init(opening: .zero)) { CGPoint(x: 400, y: 500) }
            panel.point(at: model.clips[round % 3])
            try await waitUntil { panel.isVisible }
            for _ in 0..<6 {
                try await Task.sleep(for: .milliseconds(20))
                let scroll = try #require(panel.contentView.flatMap(find))
                #expect(scroll.contentView.bounds.minY == 0, "Round \(round)")
            }
            panel.close()
        }
    }

    @Test func aHugeTextOpensQuickly() async throws {
        let store = ClipStore(file: newFile())
        // The worst case: 9 MB without a line break.
        try await store.add(text(String(repeating: "abcdefgh,", count: 1_000_000)), limits: everything)
        let model = HistoryModel(store: store)
        await model.load()
        let panel = PreviewPanel(model: model, delays: .init(opening: .zero)) { CGPoint(x: 400, y: 400) }
        let start = ContinuousClock.now
        panel.point(at: model.clips[0])
        try await waitUntil { panel.isVisible }
        #expect(ContinuousClock.now - start < .seconds(5))
        print("Huge text shown after", ContinuousClock.now - start)
        panel.close()
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"] != nil))
    func pictures() async throws {
        let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"]))
        let store = ClipStore(file: newFile())
        let long = (1...80).map { "\($0). The quick brown fox jumps over the lazy dog, again and again." }
        let image = folder.appending(path: "preview-source.png")
        let drawn = NSImage(size: CGSize(width: 900, height: 500), flipped: false) { area in
            NSGradient(starting: .systemOrange, ending: .systemBlue)?.draw(in: area, angle: 30)
            return true
        }
        let bitmap = try #require(drawn.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: image)
        try await store.add(.files([image]), from: .screenshot, limits: everything)
        try await store.add(text(long.joined(separator: "\n")), from: safari, limits: everything)
        try await store.add(text("Short note"), from: notes, limits: everything)
        let model = HistoryModel(store: store)
        await model.load()
        for isDark in [false, true] {
            NSApplication.shared.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            for (index, clip) in model.clips.enumerated() {
                let panel = PreviewPanel(model: model, delays: .init(opening: .zero)) {
                    CGPoint(x: 400, y: 600)
                }
                panel.point(at: clip)
                try await waitUntil { panel.isVisible }
                try await Task.sleep(for: .milliseconds(150))
                let view = try #require(panel.contentView)
                let shot = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: shot)
                try shot.representation(using: .png, properties: [:])?.write(
                    to: folder.appending(path: "preview-\(index)\(isDark ? "-dark" : "").png"))
                panel.close()
            }
        }
        NSApplication.shared.appearance = nil
    }
}
