import Foundation
import Testing

@testable import ZonePadCore

struct ClipTypesTests {
    @Test(arguments: [
        ("https://example.com/a?b=c", ClipType.link), (" www.example.com\n", .link),
        ("HTTP://EXAMPLE.COM", .link),
        ("name.surname@example.com", .email), ("#A1B2C3", .color), ("#fab", .color), ("#A1B2C3FF", .color),
        ("rgb(1, 2, 3)", .color), ("rgba(255 0 0 / 0.5)", .color),
        ("example.com", .text), ("see https://example.com", .text), ("file:///etc/passwd", .text),
        ("javascript:alert(1)", .text), ("user@host", .text), ("a@b@example.com", .text),
        ("mailto:a@example.com?bcc=b@example.com", .text), ("a@example.com?bcc=b@example.com", .text),
        ("#123", .text), ("#12345", .text), ("rgb(1, 2)", .text), ("rgb(1, 2, 300)", .text),
        ("rgb(a, b, c)", .text), ("", .text), ("Բարեւ", .text),
    ])
    func textIsRecognised(text: String, type: ClipType) {
        #expect(ClipRules.type(of: text) == type)
    }

    @Test func coloursAreReadExactly() {
        #expect(ClipRules.color(in: "#ff0000") == ClipColor(red: 1, green: 0, blue: 0, alpha: 1))
        #expect(ClipRules.color(in: "#0F0") == ClipColor(red: 0, green: 1, blue: 0, alpha: 1))
        #expect(
            ClipRules.color(in: "rgba(0, 0, 255, 0.5)") == ClipColor(red: 0, green: 0, blue: 1, alpha: 0.5))
    }

    @Test func onlyKnownCopyNumbersAreAccepted() throws {
        func loaded(_ action: ZoneAction) throws -> ZoneAction? {
            try JSONDecoder().decode(Zone.self, from: JSONEncoder().encode(Zone(action: action))).action
        }
        for action in [ZoneAction.pasteCopy(1), .pasteCopy(16), .openClipboard, .sequence([.pasteCopy(2)])] {
            #expect(try loaded(action) == action)
        }
        for action in [ZoneAction.pasteCopy(0), .pasteCopy(17), .pasteCopy(-1), .sequence([.pasteCopy(0)])] {
            #expect(try loaded(action) == nil)
        }
    }

    @Test func layoutsKnowWhetherTheyShowCopies() throws {
        let plain = PadLayout(name: "A", zones: [Zone(action: .openClipboard)])
        let clips = PadLayout(name: "B", zones: [Zone(action: .sequence([.media(.mute), .pasteCopy(1)]))])
        #expect(!plain.showsCopies)
        #expect(clips.showsCopies)
        let shared = try LayoutFile.read(
            JSONEncoder().encode(LayoutFile(exporting: [clips], home: "/Users/a")), home: "/Users/b")
        #expect(shared[0].zones[0].action == clips.zones[0].action)
    }

    @Test func filtersGoRound() {
        #expect(HistoryFilter.all.moved(by: 1) == .pinned)
        #expect(HistoryFilter.all.moved(by: -1) == .files)
        #expect(HistoryFilter.files.moved(by: 1) == .all)
    }

    @Test func aShortcutForEveryAppNeedsAModifier() throws {
        #expect(!Shortcut(keyCode: 0, modifiers: []).isSafeEverywhere)
        #expect(!Shortcut(keyCode: 0, modifiers: .shift).isSafeEverywhere)
        #expect(Shortcut(keyCode: 0, modifiers: [.shift, .command]).isSafeEverywhere)
        var settings = ClipboardSettings()
        settings.pastesPlain = true
        settings.shortcut = Shortcut(keyCode: 9, modifiers: [.shift, .command])
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(ClipboardSettings.self, from: data) == settings)
        settings.shortcut = Shortcut(keyCode: 9, modifiers: [])
        let unsafe = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(ClipboardSettings.self, from: unsafe).shortcut == nil)
    }
}
