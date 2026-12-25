import AppKit
import SnugbarCore
import SwiftUI
import Testing

@testable import Snugbar

@MainActor
struct AppTests {
    @Test func eachHoldKeyIsToldApartFromOtherModifiers() {
        for key in HoldKey.allCases {
            #expect(ModifierKeys(flags: key.deviceBit, holdKey: key).isHeld)
            #expect(!ModifierKeys(flags: key.deviceBit, holdKey: key).others)
            for other in HoldKey.allCases where other != key {
                #expect(!ModifierKeys(flags: other.deviceBit, holdKey: key).isHeld)
                #expect(ModifierKeys(flags: key.deviceBit | other.deviceBit, holdKey: key).others)
            }
            #expect(ModifierKeys(flags: key.deviceBit | 0x08, holdKey: key).others)
        }
    }

    @Test func scrollPhasesFollowTheSystemValues() {
        #expect(ScrollFilter.Phase(scroll: 0, momentum: 0) == .wheel)
        #expect(ScrollFilter.Phase(scroll: 1, momentum: 0) == .began)
        #expect(ScrollFilter.Phase(scroll: 128, momentum: 0) == .began)
        #expect(ScrollFilter.Phase(scroll: 2, momentum: 0) == .moving)
        #expect(ScrollFilter.Phase(scroll: 4, momentum: 0) == .ended)
        #expect(ScrollFilter.Phase(scroll: 0, momentum: 1) == .gliding)
        #expect(ScrollFilter.Phase(scroll: 0, momentum: 3) == .glideEnded)
    }

    @Test func removingOneScrollDirectionKeepsTheOther() throws {
        let event = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 30, wheel2: 40, wheel3: 0)
        )
        event.removeScroll(horizontal: true)
        #expect(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == 0)
        #expect(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 30)
    }

    @Test func mediaKeysUseTheSystemEventFormat() {
        #expect(MediaKey.playPause.eventData(isDown: true) == 0x100A00)
        #expect(MediaKey.playPause.eventData(isDown: false) == 0x100B00)
        #expect(Set(MediaKey.allCases.map(\.systemCode)).count == MediaKey.allCases.count)
    }

    @Test func permissionNameFollowsTheMacOSVersion() {
        func era(_ major: Int, _ minor: Int) -> Permission.Era {
            Permission.Era(OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0))
        }
        #expect(era(14, 0) == .accessibility)
        #expect(era(26, 4) == .accessibility)
        #expect(era(27, 2) == .deviceControl)
        #expect(era(27, 3) == .protectionOverride)
        #expect(era(28, 0) == .protectionOverride)
    }

    @Test func everyIconExists() {
        var symbols = SymbolPicker.symbols + ShortcutPreset.allCases.map(\.symbol)
        symbols += MediaKey.allCases.map(\.symbol) + SystemAction.allCases.map(\.symbol)
        symbols += PadLayout.everyday.zones.map(\.automaticSymbol)
        symbols += EdgeSlider.allCases.map(\.symbol)
        symbols += EdgePart.skips.dropFirst().flatMap { ["gobackward.\($0)", "goforward.\($0)"] }
        for symbol in symbols {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }
        #expect(Set(SymbolPicker.symbols).count == SymbolPicker.symbols.count)
    }

    @Test func missingThingsAreReported() async {
        await #expect(throws: ActionFailure.notFound) {
            try await ActionRunner().run(.openApp(bundleID: "invalid.example.missing", name: "X"))
        }
        await #expect(throws: ActionFailure.notFound) {
            try await ActionRunner().run(.openFile(path: "/missing/file"))
        }
        await #expect(throws: ActionFailure.shortcutFailed) {
            try await ActionRunner().run(.runShortcut(id: UUID().uuidString, name: "X"))
        }
    }

    @Test func aFailedStepStopsTheRest() async {
        let missing = ZoneAction.openFile(path: "/missing/file")
        let next = ZoneAction.openApp(bundleID: "invalid.example.missing", name: "X")
        await #expect(throws: ActionFailure.notFound) {
            try await ActionRunner().run(.sequence([missing, next]))
        }
    }

    @Test func wideZonesCoverTheirColumnsAndGaps() {
        let bounds = CGRect(x: 0, y: 0, width: 430, height: 320)
        let shape = PadShape(grid: .large, widths: [2])
        let frame = { ZoneGrid.frame(of: $0, in: bounds, shape: shape, spacing: 10) }
        #expect(frame(0) == CGRect(x: 0, y: 0, width: 210, height: 100))
        #expect(frame(2) == CGRect(x: 220, y: 0, width: 100, height: 100))
        #expect(frame(11) == CGRect(x: 330, y: 220, width: 100, height: 100))
    }

    @Test func shortcutsReadNaturally() {
        #expect(KeyNames.describe(Shortcut(keyCode: 49, modifiers: [.command, .shift])) == "⇧⌘Space")
        #expect(KeyNames.describe(ShortcutPreset.copy.shortcut) == "⌘C")
        #expect(KeyNames.describe(ShortcutPreset.lockScreen.shortcut) == "⌃⌘Q")
    }

    @Test func appSearchIgnoresCaseAndAccents() throws {
        let finder = try #require(InstalledApp(url: URL(filePath: "/System/Library/CoreServices/Finder.app")))
        #expect(finder.bundleID == "com.apple.finder")
        #expect(AppCatalog.filter([finder], by: " FÍND ") == [finder])
        #expect(AppCatalog.filter([finder], by: "zzz").isEmpty)
        #expect(InstalledApp(url: URL(filePath: "/Applications")) == nil)
    }

    @Test func appleShortcutLinesAreParsed() {
        let id = "8C3E1D8E-6F0B-4B51-9B0B-0C6F4D1C2A11"
        #expect(AppleShortcut(line: "Morning (work) (\(id))")?.name == "Morning (work)")
        #expect(AppleShortcut(line: "Morning (\(id))")?.id == id)
        #expect(AppleShortcut(line: "Morning") == nil)
        #expect(AppleShortcut(line: "Morning (not an id)") == nil)
    }

    @Test func padBesideThePointerStaysOnScreen() {
        let area = CGRect(x: 0, y: 0, width: 1440, height: 870)
        let size = CGSize(width: 720, height: 500)
        let room = Theme.Size.shadowRoom
        for pointer in [CGPoint(x: 0, y: 0), CGPoint(x: 1440, y: 870), CGPoint(x: 700, y: 400)] {
            let origin = OverlayPanel.origin(for: size, position: .pointer, pointer: pointer, area: area)
            let pad = CGRect(origin: origin, size: size).insetBy(dx: room, dy: room)
            #expect(area.contains(pad), "\(pointer)")
        }
    }

    @Test func aTappedButtonStaysForAMoment() async throws {
        let show = TouchShow(time: .milliseconds(120))
        let (one, two) = (Zone(action: .media(.playPause)), Zone(action: .openClipboard))
        // Left without running: gone at once.
        show.show(.button(one))
        #expect(show.isVisible)
        show.settle()
        #expect(!show.isVisible && show.part == .button(one))
        // Run: still there when the finger and the key are up, then gone by itself.
        show.show(.button(one), isDone: true)
        show.settle()
        #expect(show.isVisible)
        // The next finger keeps it open past that time.
        show.show(.button(two))
        try await Task.sleep(for: .milliseconds(250))
        #expect(show.isVisible && show.part == .button(two))
        // A slider stays for a moment, so its last level can be read.
        show.show(.slider(.volume))
        show.settle()
        #expect(show.isVisible)
        for _ in 0..<100 where show.isVisible { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!show.isVisible)
    }

    @Test func theWindowShowsWhatTheUserChose() async throws {
        let mac = TemporaryMac()
        let store = ConfigStore(file: mac.data.appending(path: "config.json"))
        let model = PadModel(store: store)
        let overlay = OverlayPanel(model: model)
        func settled(_ isRight: () -> Bool) async throws -> Bool {
            for _ in 0..<100 where !isRight() { try await Task.sleep(for: .milliseconds(20)) }
            return isRight()
        }
        let margin = Theme.Size.shadowRoom * 2
        store.edit { $0.settings.look = .touched }
        model.isPadVisible = true
        try await Task.sleep(for: .milliseconds(60))
        #expect(!overlay.isVisible)
        model.touch.show(.button(model.layouts[1].zones[0]))
        #expect(
            try await settled {
                overlay.isVisible && overlay.frame.width == Theme.Size.touched.width + margin
            })
        // Changing the setting changes the window that is open.
        store.edit { $0.settings.look = .full }
        #expect(try await settled { overlay.frame.width == Theme.Size.pad.width + margin })
        #expect(overlay.isVisible)
        store.edit { $0.settings.look = .nothing }
        #expect(try await settled { !overlay.isVisible })
        store.edit { $0.settings.look = .touched }
        #expect(
            try await settled {
                overlay.isVisible && overlay.frame.width == Theme.Size.touched.width + margin
            })
        model.touch.hide()
        #expect(try await settled { !overlay.isVisible })
    }

    @Test func draggedItemsKeepTheirKind() {
        let id = UUID()
        #expect(DragItem(DragItem.zone(3).text) == .zone(3))
        #expect(DragItem(DragItem.layout(id).text) == .layout(id))
        for other in ["", "hello", "snugbar-zone:x", "snugbar-layout:3", "https://example.com"] {
            #expect(DragItem(other) == nil)
        }
    }

    @Test func anImportShowsWhatEachButtonReallyDoes() {
        let steps: [ZoneAction] = [.openFile(path: "/tmp/x"), .openApp(bundleID: "a.b", name: "Friendly")]
        #expect(
            ZoneAction.sequence(steps).explanation(in: []) == ["Open file: /tmp/x", "Open app: a.b"])
    }

    @Test func aFileThatIsNotThereIsReported() {
        #expect(throws: LayoutTransfer.Failure.notReadable) {
            try LayoutTransfer.read(URL(filePath: "/missing/layouts.json"))
        }
    }

    @Test func levelsAreSharesOrMissing() {
        for slider in EdgeSlider.allCases {
            if let level = SystemLevels.read(slider) { #expect((0...1).contains(level)) }
        }
        #expect(SystemLevels.read(.off) == nil)
    }

    @Test func mediaTimesAreReadFromTheScript() {
        #expect(NowPlaying.parse("{\"position\":12.5,\"duration\":60}\n")?.position == 12.5)
        #expect(NowPlaying.parse("{\"position\":12.5,\"duration\":null}") == nil)
        #expect(NowPlaying.parse("") == nil)
        #expect(Strings.mediaTime(MediaTime(position: 65.9, duration: 600)) == "1:05")
        #expect(Strings.mediaTime(MediaTime(position: 65.9, duration: 7200)) == "0:01:05")
        #expect(Strings.mediaTime(nil) == "–:––")
    }

    @Test func framesFromAnEndedSessionAreNotCurrent() {
        let relay = FrameRelay()
        let first = relay.open { _, _, _ in }
        #expect(relay.isCurrent(first))
        relay.close()
        #expect(!relay.isCurrent(first))
        let second = relay.open { _, _, _ in }
        #expect(!relay.isCurrent(first))
        #expect(relay.isCurrent(second))
    }

    @Test func everySettingCanBeFound() {
        for pane in SettingsPane.allCases {
            #expect(SettingsSearch.all.contains { $0.pane == pane })
        }
        #expect(Set(SettingsPane.Group.allCases.flatMap(\.panes)) == Set(SettingsPane.allCases))
        #expect(SettingsSearch.results(for: " ").isEmpty)
        #expect(SettingsSearch.results(for: "nothing like this").isEmpty)
        #expect(SettingsSearch.results(for: "SCREENSHOT").map(\.pane) == [.saving, .notch])
        // Words match the setting or its page, in any order.
        #expect(
            SettingsSearch.results(for: "size pad")
                == [SettingsSearch.Result(title: Strings.sizeTitle, pane: .pad)])
        // The sidebar tells results apart by their titles.
        #expect(Set(SettingsSearch.all.map(\.title)).count == SettingsSearch.all.count)
    }

    @Test func settingsReopenOnTheLastPage() {
        let defaults = temporaryDefaults()
        #expect(SettingsPlace(defaults: defaults).pane == .layouts)
        SettingsPlace(defaults: defaults).pane = .storage
        #expect(SettingsPlace(defaults: defaults).pane == .storage)
        defaults.set("removed page", forKey: "settingsPane")
        #expect(SettingsPlace(defaults: defaults).pane == .layouts)
    }

    /// Writes the screens as images when SNUGBAR_SNAPSHOTS names a folder, to compare with the mockup.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"] != nil))
    func snapshots() throws {
        let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"]))
        let store = ConfigStore(file: folder.appending(path: "none.json"))
        let first = store.configuration.layouts[1].id
        store.edit {
            $0.link(LinkedApp(bundleID: "com.apple.Safari", name: "Safari"), to: first)
            $0.link(LinkedApp(bundleID: "com.apple.Notes", name: "Notes"), to: first)
        }
        store.edit { $0.settings.rightEdge = .volume }
        let apps = store.configuration.layouts[1].zones.compactMap(\.action).suffix(3)
        store.edit {
            $0.update(first) {
                $0.setZone(0, Zone(name: "Start work", action: .sequence(Array(apps)), width: 2))
            }
        }
        store.edit {
            $0.settings.clipboard.isOn = true
            $0.settings.clipboard.exclude(LinkedApp(bundleID: "com.apple.Notes", name: "Notes"))
        }
        let model = PadModel(store: store)
        model.layoutID = first
        model.highlighted = 0
        try save(OverlayContent(model: model), to: folder.appending(path: "overlay.png"))
        let clips = PadModel(store: ConfigStore(file: folder.appending(path: "none.json")))
        clips.store.edit { $0.add(.clips) }
        clips.layoutID = clips.layouts.last?.id
        clips.highlighted = 1
        let long =
            "Thanks for the photos! Thursday at 10 works for me. I'll bring the plans and the keys with me."
        let copies: [(ClipType, String)] = [
            (.text, long), (.text, "BE71 0961 2345 6769"), (.link, "https://example.com/spring/garden"),
            (.color, "#4F7CAC"), (.image, "Screenshot at 14.32.png"), (.file, "Invoice.pdf and 2 more"),
            (.email, "name@example.com"), (.text, "42"),
        ]
        clips.copies = copies.enumerated().map { index, copy in
            Clip(
                id: index, kind: copy.0 == .file || copy.0 == .image ? .files : .text, type: copy.0,
                title: copy.1, name: index == 1 ? "Bank account" : "", isPinned: index == 1, recency: 0,
                size: 0,
                source: copy.0 == .file
                    ? URL(filePath: "/tmp/Invoice.pdf")
                    : copy.0 == .image
                        ? folder.appending(path: "overlay.png") : nil, hasWords: false, excerpt: "",
                origin: .unknown, madeAt: .now, isTimeExact: true)
        }
        try save(OverlayContent(model: clips), to: folder.appending(path: "clips.png"))
        try saveTouched(clips: clips, in: folder)
        clips.copies = nil
        try save(OverlayContent(model: clips), to: folder.appending(path: "clips-off.png"))
        let sliding = PadModel(store: store)
        sliding.layoutID = first
        sliding.slidingEdge = .right
        sliding.slideCancel = .offered
        try save(OverlayContent(model: sliding), to: folder.appending(path: "slider.png"))
        let controls = PadModel(store: store)
        controls.levels = [.volume: 0.45, .brightness: 0.8]
        controls.slidingEdge = .right
        controls.isAlwaysOn = true
        try save(OverlayContent(model: controls), to: folder.appending(path: "controls.png"))
        let pad = store.configuration.layouts[0].id
        let everywhere = PadModel(store: ConfigStore(file: folder.appending(path: "none.json")))
        everywhere.store.edit {
            $0.update($0.layouts[0].id) {
                $0.controls[.bottom] = EdgePart(.slider, slider: .media, skip: 10)
                $0.controls[.right] = EdgePart(.buttons, buttons: 4)
                $0.setZone(12, Zone(action: .media(.keyboardUp)))
                $0.setZone(13, Zone(action: .media(.keyboardDown)))
                $0.setZone(14, Zone(action: .openApp(bundleID: "com.apple.Safari", name: "Safari")))
            }
        }
        everywhere.levels = [.brightness: 0.6]
        everywhere.media = MediaTime(position: 1890, duration: 3700)
        everywhere.slidingEdge = .bottom
        let upright = PadModel(store: ConfigStore(file: folder.appending(path: "none.json")))
        upright.store.edit {
            $0.update($0.layouts[0].id) { $0.controls[.left] = EdgePart(.slider, slider: .media, skip: 5) }
        }
        upright.media = everywhere.media
        try save(OverlayContent(model: upright), to: folder.appending(path: "skip-side.png"))
        try save(OverlayContent(model: everywhere), to: folder.appending(path: "edges.png"))
        for (name, state) in [
            ("offered", PadModel.SlideCancel.offered), ("holding", .holding), ("done", .done),
        ] {
            everywhere.slideCancel = state
            try save(OverlayContent(model: everywhere), to: folder.appending(path: "cancel-\(name).png"))
        }
        everywhere.slideCancel = nil
        // One wide button.
        everywhere.store.edit {
            $0.update($0.layouts[0].id) { $0.controls[.top] = EdgePart(.buttons, buttons: 1) }
        }
        for (name, zone) in [("edges-slider", 4), ("edges-buttons", 12)] {
            try save(
                LayoutsPane(
                    store: everywhere.store, startLayout: everywhere.layout.id, zone: zone,
                    place: SettingsPlace(), setSuspended: { _ in }
                )
                .frame(width: Theme.Size.settingsWindow.width, height: 1000)
                .background(Theme.Palette.window),
                to: folder.appending(path: "\(name).png"))
        }
        try save(
            LayoutsPane(
                store: store, startLayout: pad, place: SettingsPlace(), setSuspended: { _ in }
            )
            .frame(width: Theme.Size.settingsWindow.width, height: 1000)
            .background(Theme.Palette.window),
            to: folder.appending(path: "controls-editor.png"))
        try save(
            PermissionView(era: .protectionOverride, openSettings: {}, dismiss: {}),
            to: folder.appending(path: "permission.png"))
        try save(
            ImportReview(layouts: store.configuration.layouts, add: {}),
            to: folder.appending(path: "import.png"))
        for size in MirrorSettings.Size.allCases {
            store.edit {
                $0.settings.mirror.size = size
                $0.settings.mirror.shape = size == .small ? .circle : .rounded
            }
            let mirror = Mirror(settings: store, camera: FakeCamera(), showsWindow: false)
            mirror.open()
            mirror.isPinned = true
            let area = Theme.Size.mirror(size, store.settings.mirror.shape)
            try save(
                MirrorView(mirror: mirror).frame(width: area.width, height: area.height),
                to: folder.appending(path: "mirror-\(size.rawValue).png"))
            mirror.stop()
        }
        try save(
            MessageView(text: Strings.micMuted, symbol: "mic.slash.fill"),
            to: folder.appending(path: "message.png"))
        try save(
            LayoutsPane(
                store: clips.store, startLayout: clips.layout.id, zone: 11, place: SettingsPlace(),
                setSuspended: { _ in }
            )
            .frame(width: Theme.Size.settingsWindow.width, height: 1300)
            .background(Theme.Palette.window),
            to: folder.appending(path: "clips-editor.png"))
    }

    private func saveTouched(clips model: PadModel, in folder: URL) throws {
        model.levels = [.volume: 0.45]
        model.media = MediaTime(position: 1890, duration: 3700)
        let parts: [(String, TouchShow.Part, PadModel.SlideCancel?)] = [
            ("app", .button(Zone(action: .openApp(bundleID: "com.apple.Safari", name: "Safari"))), nil),
            ("copy", .button(Zone(action: .pasteCopy(1))), nil),
            ("volume", .slider(.volume), .offered), ("media", .slider(.media), .offered),
            ("holding", .slider(.volume), .holding), ("done", .slider(.volume), .done),
            ("skip", .skip(seconds: 10, forward: true), nil), ("layout", .layout(model.layouts[1]), nil),
        ]
        for (name, part, cancel) in parts {
            model.touch.show(part)
            model.slideCancel = cancel
            try save(TouchedView(model: model), to: folder.appending(path: "touched-\(name).png"))
        }
        model.slideCancel = nil
        for look in PadLook.allCases {
            model.store.edit { $0.settings.look = look }
            try save(
                PadPane(model: model, setEnabled: { _ in })
                    .frame(width: Theme.Size.formWidth + 60, height: 760).background(Theme.Palette.window),
                to: folder.appending(path: "look-\(look.rawValue).png"))
        }
    }

    // Two tests, because drawing every page takes long and these can run side by side.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"] != nil))
    func lightPages() throws { try savePages(isDark: false) }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"] != nil))
    func darkPages() throws { try savePages(isDark: true) }

    private func savePages(isDark: Bool) throws {
        let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"]))
        let store = ConfigStore(file: folder.appending(path: "none.json"))
        store.edit {
            $0.link(LinkedApp(bundleID: "com.apple.Safari", name: "Safari"), to: $0.layouts[1].id)
            $0.settings.clipboard.isOn = true
            $0.settings.clipboard.exclude(LinkedApp(bundleID: "com.apple.Notes", name: "Notes"))
            $0.settings.awake.isOn = true
            $0.settings.awake.rules = [
                AwakeRule(.app, app: LinkedApp(bundleID: "com.apple.Safari", name: "Safari")),
                AwakeRule(.schedule),
            ]
            $0.settings.mic.isOn = true
            $0.settings.watch.isOn = true
            $0.settings.mirror.isOn = true
            $0.settings.mouse.isOn = true
            $0.settings.keys.isOn = true
            $0.settings.uninstaller.isOn = true
            $0.settings.cleaner.isOn = true
            $0.settings.stats.isOn = true
            $0.settings.stats.look = .both
            $0.settings.background.isOn = true
            $0.settings.archives.isOn = true
            $0.settings.notch.isOn = true
            $0.settings.dock.isOn = true
            $0.settings.torrents.isOn = true
            $0.settings.torrents.onlyVPN = true
            $0.settings.torrents.hasSlowTimes = true
            $0.settings.awake.worksWithLidClosed = true
            $0.settings.rules.isOn = true
            $0.settings.rules.isPaused = true
            var rules = Strings.readyMade
            rules[2].isOn = true
            $0.settings.rules.folders = [RuleFolder(path: Files.home + "/Downloads", rules: rules)]
        }
        let model = PadModel(store: store)
        let history = HistoryController(
            settings: store, store: ClipStore(file: folder.appending(path: "none/history.sqlite")),
            runner: ActionRunner(), pasteboard: .withUniqueName(),
            screenshots: ScreenshotWatcher { folder })
        let tools = ToolHost.standIns(settings: store)
        tools.start()
        defer { tools.stop() }
        for pane in SettingsPane.allCases {
            let view = SettingsView(
                model: model, history: history, tools: tools, place: SettingsPlace(pane),
                actions: SettingsView.Actions(
                    setSuspended: { _ in }, setPadEnabled: { _ in }, allowAccess: {},
                    versions: NewVersions(
                        settings: store, defaults: temporaryDefaults(), current: "0.1.0", ask: { .nothing })))
            try save(
                view.frame(width: Theme.Size.settingsWindow.width, height: 900),
                to: folder.appending(path: "\(pane.rawValue)\(isDark ? "-dark" : "").png"), isDark: isDark)
        }
    }

    /// The tools that find and remove things, with invented files.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"] != nil))
    func toolSnapshots() async throws {
        let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"]))
        let mac = TemporaryMac()
        let store = ConfigStore(file: mac.data.appending(path: "config.json"))
        store.edit {
            $0.settings.uninstaller.isOn = true
            $0.settings.cleaner.isOn = true
            $0.settings.background.isOn = true
            $0.settings.keys.isOn = true
        }
        let library = mac.home + "/Library"
        for (name, id) in [
            ("Draw", "com.maker.draw"), ("Write", "com.maker.write"), ("Notes Plus", "org.plus.notes"),
        ] {
            try mac.addApp(name, id)
        }
        for path in [
            "Preferences/com.maker.draw.plist", "Caches/com.maker.draw/a", "Application Support/Draw/a",
            "Application Support/Maker/a", "LaunchAgents/com.maker.draw.helper.plist",
            "LaunchAgents/empty.plist",
        ] {
            try mac.write(library + "/" + path, Data(count: 40_000))
        }
        try mac.write(mac.root + "/Library/LaunchDaemons/com.maker.draw.plist")
        for (label, program) in [
            ("com.maker.sync", "/bin/ls"), ("com.gone.updater", "/nothing"),
            ("homebrew.mxcl.redis", "/bin/ls"),
        ] {
            let data = try PropertyListSerialization.data(
                fromPropertyList: ["Label": label, "Program": program, "KeepAlive": true], format: .xml,
                options: 0)
            try mac.write("\(library)/LaunchAgents/\(label).plist", data)
        }
        let scanner = FakeScanner()
        let mark = try #require(FileMark(library + "/Caches/com.maker.draw"))
        for (index, item) in [
            (CleanKind.appCaches, "com.apple.Safari"), (.appCaches, "com.maker.draw"), (.logs, "Draw"),
            (.projectBuilds, "website/node_modules"), (.largeFiles, "holiday.mov"),
        ].enumerated() {
            scanner.items.append(
                CleanFound(
                    mark: mark, kind: item.0, name: item.1, size: Int64(900 - index * 150) * 1_000_000,
                    changed: .now, owner: index == 0 ? "com.apple.finder" : nil))
        }
        var background = mac.background()
        background.launchctl = Launchctl { $0.first == "print" ? "\tstate = running\n" : "" }
        let cleaner = Cleaner(
            settings: store, scanner: scanner, folder: mac.data.appending(path: "Cleaner"), home: mac.home,
            trash: mac.trash, readsFree: { 48_000_000_000 }, remind: { _ in })
        for app in try FileManager.default.contentsOfDirectory(atPath: mac.apps) {
            guard let id = Bundle(path: mac.apps + "/" + app)?.bundleIdentifier else { continue }
            try mac.write(mac.home + "/Library/Containers/\(id)/a")
        }
        var around = mac.uninstaller()
        around.hasFullAccess = { false }
        let uninstaller = Uninstaller(settings: store, around: around)
        let items = BackgroundItems(settings: store, around: background)
        let tap = FakeKeyTap()
        let keys = ShowKeys(settings: store, tap: tap, readsSecret: { false }, showsWindow: false)
        let tools = ToolHost(
            settings: store,
            make: { id, _ in
                switch id {
                case .cleaner: cleaner
                case .uninstaller: uninstaller
                case .background: items
                default: keys
                }
            })
        tools.start()
        store.edit { $0.settings.cleaner.hasLooked = true }
        await cleaner.scan()
        await items.refresh()
        uninstaller.look()
        for _ in 0..<200 where uninstaller.apps.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        uninstaller.open(try #require(uninstaller.apps.first))
        for _ in 0..<200 where uninstaller.review == nil { try await Task.sleep(for: .milliseconds(5)) }
        func page(_ content: some View, _ name: String) throws {
            for isDark in [false, true] {
                try save(
                    content.frame(width: 900, height: 900).foregroundStyle(Theme.Palette.onWindow)
                        .background(Theme.Palette.window),
                    to: folder.appending(path: "tool-\(name)\(isDark ? "-dark" : "").png"), isDark: isDark)
            }
        }
        try page(CleanerPane(store: store, tools: tools), "cleaner")
        for isDark in [false, true] {
            try save(
                LeftoverView(tool: uninstaller)
                    .frame(width: Theme.Size.toolWindow.width, height: Theme.Size.toolWindow.height)
                    .foregroundStyle(Theme.Palette.onWindow).background(Theme.Palette.window),
                to: folder.appending(path: "leftover\(isDark ? "-dark" : "").png"), isDark: isDark)
            let users = [
                DeviceUser(device: .mic, app: "zoom", name: "Zoom", isCertain: true),
                DeviceUser(device: .camera, app: "zoom", name: "Zoom", isCertain: false),
            ]
            let finder = FakeUsers()
            let watch = DeviceWatch(
                settings: store, finder: finder, file: mac.data.appending(path: "uses.json"),
                isAway: { false }, say: { _ in })
            finder.users = Set(users)
            finder.onChange?()
            try save(
                WatchHistoryView(watch: watch)
                    .frame(width: Theme.Size.toolWindow.width, height: Theme.Size.toolWindow.height)
                    .foregroundStyle(Theme.Palette.onWindow).background(Theme.Palette.window),
                to: folder.appending(path: "watch-window\(isDark ? "-dark" : "").png"), isDark: isDark)
            watch.stop()
        }
        try page(UninstallerPane(store: store, tools: tools), "uninstaller")
        try page(BackgroundPane(store: store, tools: tools), "background")
        keys.toggle()
        store.edit { $0.settings.keys.showsZones = true }
        keys.zoneUsed("Start work")
        for _ in 0..<3 {
            tap.onKey?(KeyFacts(keyCode: 36, modifiers: [.command, .shift], characters: "\r"))
        }
        try save(
            KeysView(tool: keys).frame(width: 700, height: 200).background(Theme.Palette.desktop),
            to: folder.appending(path: "keys-screen.png"))
        try save(ClickRing().frame(width: 44, height: 44), to: folder.appending(path: "keys-ring.png"))
        try save(
            OfferView(
                title: Strings.appWasRemoved("Draw"), note: Strings.filesStayed(5, 1_200_000_000),
                symbol: "shippingbox", button: Strings.look, accept: {}, dismiss: {}),
            to: folder.appending(path: "offer.png"))
        let stats = Stats(settings: store, reader: FakeStats(), power: FakePower(), showsItem: false)
        for _ in 0..<70 { stats.look() }
        stats.setOpen(true)
        try await Task.sleep(for: .milliseconds(100))
        try save(
            StatsCards(stats: stats).background(Theme.Palette.window),
            to: folder.appending(path: "stats-cards.png"))
        for look in StatsSettings.Look.allCases {
            let parts = StatKind.allCases.map { StatPart($0, stats: stats) }
            try save(
                Image(nsImage: StatPart.image(parts, look: look)).padding(4),
                to: folder.appending(path: "stats-bar-\(look.rawValue).png"))
        }
        let awake = KeepAwake(settings: store, sleep: FakeSleep(), power: FakePower())
        let mic = MicMute(
            settings: store, microphones: FakeMicrophones(), defaults: temporaryDefaults(), say: { _ in })
        let all = ToolHost(
            settings: store,
            make: { id, _ in
                switch id {
                case .keepAwake: awake
                case .micMute: mic
                case .stats: stats
                case .cleaner: cleaner
                case .uninstaller: uninstaller
                case .background: items
                case .keys: keys
                default: FakeTool()
                }
            })
        store.edit {
            $0.settings.awake.isOn = true
            $0.settings.mic.isOn = true
            $0.settings.stats.isOn = true
            $0.settings.mirror.isOn = true
            $0.settings.watch.isOn = true
        }
        all.start()
        awake.turnOn(until: .now.addingTimeInterval(84 * 60 - 5))
        uninstaller.closeReview()
        cleaner.checkSpace()
        try await Task.sleep(for: .milliseconds(300))
        let windows = ToolWindows(store: store, tools: all, openPage: { _ in }, allowAccess: {})
        for id in ToolID.allCases {
            guard let size = ToolWindows.size(of: id), let content = windows.content(of: id) else { continue }
            for isDark in [false, true] {
                try save(
                    ToolFrame(id: id, openSettings: {}, content: content)
                        .frame(width: size.width, height: size.height)
                        .foregroundStyle(Theme.Palette.onWindow).background(Theme.Palette.window),
                    to: folder.appending(path: "window-\(id.rawValue)\(isDark ? "-dark" : "").png"),
                    isDark: isDark)
            }
        }
        for name in ["net.gone.Hand-Mirror", "com.shazam.mac.ShazamHelper", "com.maker.paint"] {
            try mac.write("\(library)/Containers/\(name)/a")
        }
        uninstaller.list = .gone
        uninstaller.lookForOrphans()
        for _ in 0..<200 where uninstaller.isLookingForOrphans { try await Task.sleep(for: .milliseconds(5)) }
        uninstaller.choose(orphans: ["com.shazam.mac", "net.gone.Hand-Mirror"], true)
        for isDark in [false, true] {
            try save(
                ToolFrame(
                    id: .uninstaller, openSettings: {}, content: AnyView(UninstallerWindow(tool: uninstaller))
                )
                .frame(width: Theme.Size.toolWindow.width, height: Theme.Size.toolWindow.height)
                .foregroundStyle(Theme.Palette.onWindow).background(Theme.Palette.window),
                to: folder.appending(path: "orphans\(isDark ? "-dark" : "").png"), isDark: isDark)
        }
        let picker = ToolPicker(store: store, tools: all)
        for look in ToolLook.allCases {
            picker.look = look
            try save(
                ToolPickerView(picker: picker, open: { _ in }, openAll: {})
                    .frame(width: 680).background(Theme.Palette.window),
                to: folder.appending(path: "picker-\(look.rawValue).png"), isDark: true)
        }
        all.stop()
        tools.stop()
    }

    /// Archives, folder rules and the notch, with invented files.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"] != nil))
    func lastToolSnapshots() async throws {
        let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SNUGBAR_SNAPSHOTS"]))
        let mac = TemporaryMac()
        let store = ConfigStore(file: mac.data.appending(path: "config.json"))
        let inbox = mac.home + "/Downloads"
        for name in ["Installer.dmg", "Screenshot 1.png", "Screenshot 2.png", "Report.pdf"] {
            try mac.write(inbox + "/" + name, Data(count: 400_000))
        }
        func window(_ id: ToolID, _ content: some View, _ name: String) throws {
            for isDark in [false, true] {
                try save(
                    ToolFrame(id: id, openSettings: {}, content: AnyView(content))
                        .frame(width: Theme.Size.toolWindow.width, height: Theme.Size.toolWindow.height)
                        .foregroundStyle(Theme.Palette.onWindow).background(Theme.Palette.window),
                    to: folder.appending(path: "last-\(name)\(isDark ? "-dark" : "").png"), isDark: isDark)
            }
        }
        let archives = Archives(
            settings: store, program: .test(), owners: FakeOwners(), folder: mac.data, home: mac.home,
            trash: mac.trash, reveal: { _ in })
        try window(.archives, ArchiveView(tool: archives), "archive-empty")
        let zip = try await ArchiveProgram.test().pack([URL(filePath: inbox)], asZip: true)
        store.edit { $0.settings.archives.looksFirst = true }
        archives.open([zip], isQuiet: true)
        for _ in 0..<400 where archives.state != .ready { try await Task.sleep(for: .milliseconds(5)) }
        try window(.archives, ArchiveView(tool: archives), "archive-list")
        await archives.unpack()
        try window(.archives, ArchiveView(tool: archives), "archive-done")
        var rules = Strings.readyMade
        rules[2].isOn = true
        store.edit { $0.settings.rules.folders = [RuleFolder(path: inbox, rules: rules)] }
        var now = Date.now
        let tool = FolderRules(
            settings: store, home: mac.home, folder: mac.data.appending(path: "Rules"), trash: mac.trash,
            program: .test(), now: { now }, tell: { _, _ in }, runShortcut: { _, _ in false }, ask: { _ in })
        tool.settingsChanged()
        now += 300
        await tool.check()
        try window(.rules, RulesWindow(store: store, tool: tool), "rules")
        try window(.rules, RulesWindow(store: store, tool: tool, tab: .diary), "diary")
        for isDark in [false, true] {
            try save(
                RuleEditor(
                    store: store, tool: tool, folder: inbox, onlyPreview: false, rule: rules[0], isNew: false),
                to: folder.appending(path: "last-editor\(isDark ? "-dark" : "").png"), isDark: isDark)
        }
        tool.stop()
        store.edit {
            $0.settings.awake.isOn = true
            $0.settings.mic.isOn = true
            $0.settings.mirror.isOn = true
        }
        let tools = ToolHost.standIns(settings: store)
        tools.start()
        defer { tools.stop() }
        let plan = AwakeRule(.schedule)
        store.edit {
            $0.settings.awake.rules = [plan, AwakeRule(.processor), AwakeRule(.screen)]
        }
        if let awake = tools.awake {
            for isDark in [false, true] {
                try save(
                    Form { AwakeRuleSection(store: store, awake: awake, opened: plan.id) }
                        .formStyle(.grouped).frame(width: Theme.Size.formWidth, height: 620)
                        .background(Theme.Palette.window),
                    to: folder.appending(path: "last-awake\(isDark ? "-dark" : "").png"), isDark: isDark)
            }
        }
        tools.awake?.turnOn(for: .untilOff)
        let notch = Notch(
            settings: store, tools: tools, meetings: FakeMeetings(), power: FakePower(), folder: mac.data,
            showsWindow: false, ring: {})
        store.edit { $0.settings.notch.cards = NotchCard.allCases }
        notch.settingsChanged()
        await notch.askForCalendar()
        notch.setOpen()
        for card in NotchCard.allCases {
            notch.card = card
            if card == .shelf {
                notch.add(["Report.pdf", "Installer.dmg"].map { URL(filePath: inbox + "/" + $0) })
            }
            if card == .timer { notch.startCountdown(minutes: 25) }
            try save(
                NotchView(notch: notch)
                    .frame(
                        width: Theme.Size.notchBody(notch.card).width,
                        height: Theme.Size.notchBody(notch.card).height),
                to: folder.appending(path: "notch-\(card.rawValue).png"))
        }
        // As they lie on the screen, over a colour that shows every gap.
        let neck = CGSize(width: 185, height: 33.5)
        try save(
            VStack(spacing: Theme.Space.extraLarge) {
                HStack(spacing: 0) {
                    NotchSigns(signs: [.recording], end: nil).frame(height: neck.height)
                    NotchNeck(isOpen: false, hasSigns: true).frame(width: neck.width, height: neck.height)
                }
                VStack(spacing: 0) {
                    NotchNeck(isOpen: true, hasSigns: true)
                        .frame(width: neck.width + 2 * Theme.Radius.notch, height: neck.height)
                    NotchView(notch: notch)
                        .frame(
                            width: Theme.Size.notchBody(notch.card).width,
                            height: Theme.Size.notchBody(notch.card).height)
                }
            }
            .padding(Theme.Space.large).background(Theme.Palette.desktop),
            to: folder.appending(path: "notch-joined.png"))
        try save(
            NotchSigns(signs: NotchSign.allCases, end: .now + 600).frame(height: 34),
            to: folder.appending(path: "notch-signs.png"))
        notch.stop()
    }

    /// The window of a tool, in its size.
    static func saveWindow(_ view: some View, to url: URL, isDark: Bool) throws {
        try save(
            view.frame(width: Theme.Size.toolWindow.width, height: Theme.Size.toolWindow.height)
                .foregroundStyle(Theme.Palette.onWindow).background(Theme.Palette.window),
            to: url, isDark: isDark)
    }

    private func save(_ view: some View, to url: URL, isDark: Bool = false) throws {
        try Self.save(view, to: url, isDark: isDark)
    }

    private static func save(_ view: some View, to url: URL, isDark: Bool) throws {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        host.frame.size = host.fittingSize
        // Lists draw their rows only inside a window. This one is never shown.
        let window = NSWindow(
            contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.3)
        let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        try #require(image.representation(using: .png, properties: [:])).write(to: url)
    }
}
