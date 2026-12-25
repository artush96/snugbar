import Foundation
import Testing

@testable import SnugbarCore

struct ConfigurationTests {
    private func configuration(_ names: String...) throws -> Configuration {
        try Configuration(layouts: names.map { PadLayout(name: $0) })
    }

    @Test func aHiddenPadStaysHidden() throws {
        func settings(_ json: String) throws -> AppSettings {
            try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        }
        let hidden = try settings(#"{"position":"hidden"}"#)
        #expect(hidden.look == .nothing && hidden.position == .bottom)
        #expect(try settings("{}").look == .full)
        #expect(try settings(#"{"position":"pointer","look":"odd"}"#).look == .full)
        for look in PadLook.allCases {
            var changed = AppSettings()
            changed.look = look
            changed.position = .pointer
            #expect(
                try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(changed)) == changed)
        }
    }

    private func decode(_ json: String) throws -> Configuration {
        try JSONDecoder().decode(Configuration.self, from: Data(json.utf8))
    }

    @Test func survivesSavingAndLoading() throws {
        var original = try configuration("A", "B")
        let actions: [ZoneAction] = [
            .openApp(bundleID: "a.b", name: "App"), .openFile(path: "/tmp"),
            .openLink(try #require(WebLink.parse("example.com"))),
            .shortcut(Shortcut(keyCode: 12, modifiers: [.command, .control])), .media(.mute),
            .system(.missionControl), .runShortcut(id: "x", name: "Y"), .goToLayout(original.layouts[1].id),
        ]
        original.update(original.layouts[0].id) { layout in
            layout.grid = .medium
            for (index, action) in actions.enumerated() {
                layout.setZone(index, Zone(name: "N", symbol: "star", action: action))
            }
        }
        original.update(original.layouts[1].id) {
            $0.setZone(0, Zone(action: .sequence(actions.filter(\.canBeStep)), width: 3))
        }
        original.settings.holdKey = .function
        original.settings.swipe.axis = .vertical
        original.settings.leftEdge = .brightness
        let copy = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(original))
        #expect(copy == original)
    }

    @Test func unknownValuesFallBackWithoutLosingTheRest() throws {
        let id = UUID().uuidString
        let result = try decode(
            """
            {"version":1,"settings":{"holdKey":"leftElbow","size":"large"},"layouts":[{"id":"\(id)","name":"A",
            "grid":{"columns":0,"rows":-1},"zones":[{"name":"X","action":{"launchRocket":{}}},
            {"action":{"openLink":{"_0":"file:///etc/passwd"}}},{"action":{"media":{"_0":"mute"}}}]}]}
            """)
        #expect(result.settings.holdKey == .rightCommand)
        #expect(result.settings.size == .large)
        #expect(result.layouts[0].grid == .large)
        #expect(result.layouts[0].zones.count == PadLayout.capacity)
        #expect(result.layouts[0].zones[0] == Zone(name: "X"))
        #expect(result.layouts[0].zones[1].action == nil)
        #expect(result.layouts[0].zones[2].action == .media(.mute))
    }

    @Test func refusesNewerOrEmptyFiles() {
        #expect(throws: Configuration.Invalid.newerVersion) { try decode(#"{"version":99,"layouts":[]}"#) }
        #expect(throws: Configuration.Invalid.noLayouts) { try decode(#"{"version":1,"layouts":[]}"#) }
    }

    @Test func steppingLoopsOnlyWhenAsked() throws {
        var config = try configuration("A", "B", "C")
        let ids = config.layouts.map(\.id)
        #expect(config.layout(from: ids[0], step: 1)?.id == ids[1])
        #expect(config.layout(from: ids[2], step: 1)?.id == ids[0])
        #expect(config.layout(from: ids[0], step: -1)?.id == ids[2])
        config.settings.swipe.loops = false
        #expect(config.layout(from: ids[2], step: 1) == nil)
        #expect(try configuration("Only").layout(from: ids[0], step: 1) == nil)
    }

    @Test func aMovedLayoutTakesTheTargetsPlace() throws {
        var config = try configuration("A", "B", "C", "D")
        let ids = config.layouts.map(\.id)
        config.move(ids[0], toPlaceOf: ids[2])
        #expect(config.layouts.map(\.name) == ["B", "C", "A", "D"])
        config.move(ids[3], toPlaceOf: ids[1])
        #expect(config.layouts.map(\.name) == ["D", "B", "C", "A"])
        config.move(ids[3], toPlaceOf: ids[0])
        #expect(config.layouts.map(\.name) == ["B", "C", "A", "D"])
        config.move(ids[0], toPlaceOf: ids[0])
        config.move(UUID(), toPlaceOf: ids[0])
        #expect(config.layouts.map(\.name) == ["B", "C", "A", "D"])
        #expect(config.layout(from: ids[1], step: 1)?.id == ids[2])
    }

    private let safari = LinkedApp(bundleID: "com.apple.Safari", name: "Safari")

    @Test func theFrontAppOpensItsOwnLayout() throws {
        var config = try configuration("A", "B", "C")
        let ids = config.layouts.map(\.id)
        config.link(safari, to: ids[1])
        #expect(config.startLayout(forApp: safari.bundleID, lastUsed: ids[2]).id == ids[1])
        #expect(config.startLayout(forApp: "other", lastUsed: ids[2]).id == ids[0])
        #expect(config.startLayout(forApp: nil, lastUsed: nil).id == ids[0])
        config.settings.startLayout = .lastUsed
        #expect(config.startLayout(forApp: safari.bundleID, lastUsed: ids[2]).id == ids[1])
        #expect(config.startLayout(forApp: "other", lastUsed: ids[2]).id == ids[2])
        #expect(config.startLayout(forApp: "other", lastUsed: UUID()).id == ids[0])
    }

    @Test func anAppBelongsToOneLayout() throws {
        var config = try configuration("A", "B")
        let ids = config.layouts.map(\.id)
        config.link(safari, to: ids[0])
        config.link(safari, to: ids[0])
        #expect(config.layouts[0].apps == [safari])
        config.link(safari, to: ids[1])
        #expect(config.layouts.map(\.apps) == [[], [safari]])
        config.unlink(safari.bundleID)
        #expect(config.layout(linkedTo: safari.bundleID) == nil)
        config.link(safari, to: UUID())
        #expect(config.layouts.map(\.apps) == [[], []])
    }

    @Test func aFullLayoutDoesNotTakeAnAppFromAnother() throws {
        var config = try configuration("A", "B")
        let ids = config.layouts.map(\.id)
        for index in 0..<30 { config.link(LinkedApp(bundleID: "\(index)", name: "X"), to: ids[0]) }
        #expect(config.layouts[0].apps.count == Configuration.maxAppsPerLayout)
        config.link(safari, to: ids[1])
        config.link(safari, to: ids[0])
        #expect(config.layouts[1].apps == [safari])
    }

    @Test func appLinksSurviveSavingAndRepeatsAreDropped() throws {
        let layouts = [PadLayout(name: "A", apps: [safari, safari]), PadLayout(name: "B", apps: [safari])]
        let config = try Configuration(layouts: layouts)
        #expect(config.layouts.map(\.apps) == [[safari], []])
        #expect(try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(config)) == config)
    }

    @Test func aSequenceWithAnythingForbiddenBecomesEmpty() throws {
        let good = ZoneAction.media(.mute)
        let bad = ZoneAction.openLink(try #require(URL(string: "file:///etc/passwd")))
        func reload(_ steps: [ZoneAction]) throws -> ZoneAction? {
            let data = try JSONEncoder().encode(Zone(action: .sequence(steps)))
            return try JSONDecoder().decode(Zone.self, from: data).action
        }
        #expect(try reload([good, good]) == .sequence([good, good]))
        #expect(try reload([]) == nil)
        #expect(try reload([good, bad]) == nil)
        #expect(try reload([good, .goToLayout(UUID())]) == nil)
        #expect(try reload([.sequence([good])]) == nil)
        #expect(try reload(Array(repeating: good, count: ZoneAction.maxSteps + 1)) == nil)
    }

    @Test func widthsFromAFileStayInRange() throws {
        for (text, width) in [("99", 4), ("-1", 1), ("\"x\"", 1), ("2", 2)] {
            let zone = try JSONDecoder().decode(Zone.self, from: Data(#"{"width":\#(text)}"#.utf8))
            #expect(zone.width == width)
        }
    }

    @Test func filesFromBeforeAppLinksStillLoad() throws {
        let result = try decode(
            #"{"version":1,"layouts":[{"id":"\#(UUID().uuidString)","name":"Mine","zones":[{"name":"X"}]}]}"#)
        #expect(result.layouts[0].name == "Mine")
        #expect(result.layouts[0].apps.isEmpty)
    }

    @Test func deletingClearsLinksAndKeepsTheLastLayout() throws {
        var config = try configuration("A", "B")
        let (first, second) = (config.layouts[0].id, config.layouts[1].id)
        config.update(first) { $0.setZone(0, Zone(name: "Jump", action: .goToLayout(second))) }
        config.delete(second)
        #expect(config.layouts[0].zones[0] == Zone())
        config.delete(first)
        #expect(config.layouts.count == 1)
    }

    @Test func limitsAreEnforced() throws {
        var config = try configuration("A")
        for _ in 0..<50 { config.add(PadLayout(name: String(repeating: "x", count: 99))) }
        #expect(config.layouts.count == Configuration.maxLayouts)
        #expect(config.layouts[1].name.count == PadLayout.maxNameLength)
    }

    @Test func aSmallerGridHidesZonesWithoutLosingThem() {
        var layout = PadLayout(name: "A")
        layout.setZone(11, Zone(name: "Last"))
        layout.grid = .small
        #expect(layout.shape().visibleZones.count == 6)
        layout.grid = .large
        #expect(layout.shape().visibleZones.last == 11 && layout.zones[11].name == "Last")
    }

    @Test func swipeDirectionsShareOneList() {
        var swipe = SwipeSettings()
        #expect(SwipeDirection.allCases.map { swipe.step(for: $0) } == [1, -1, 1, -1])
        swipe.isReversed = true
        #expect(swipe.step(for: .left) == -1)
        swipe.axis = .horizontal
        #expect(swipe.step(for: .up) == nil)
        swipe.axis = .vertical
        #expect(swipe.step(for: .left) == nil)
        swipe.axis = .off
        #expect(SwipeDirection.allCases.allSatisfy { swipe.step(for: $0) == nil })
    }

    @Test func onlyWebLinksAreAccepted() {
        #expect(WebLink.parse(" example.com/a ")?.absoluteString == "https://example.com/a")
        #expect(WebLink.parse("http://example.com") != nil)
        for bad in ["", "   ", "file:///etc", "javascript://x", "https://"] {
            #expect(WebLink.parse(bad) == nil)
        }
    }
}
