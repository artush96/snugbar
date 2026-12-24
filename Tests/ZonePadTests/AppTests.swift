import AppKit
import SwiftUI
import Testing
import ZonePadCore

@testable import ZonePad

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

    @Test func draggedItemsKeepTheirKind() {
        let id = UUID()
        #expect(DragItem(DragItem.zone(3).text) == .zone(3))
        #expect(DragItem(DragItem.layout(id).text) == .layout(id))
        for other in ["", "hello", "zonepad-zone:x", "zonepad-layout:3", "https://example.com"] {
            #expect(DragItem(other) == nil)
        }
    }

    @Test func framesFromAnEndedSessionAreNotCurrent() {
        let relay = FrameRelay()
        let first = relay.open { _, _ in }
        #expect(relay.isCurrent(first))
        relay.close()
        #expect(!relay.isCurrent(first))
        let second = relay.open { _, _ in }
        #expect(!relay.isCurrent(first))
        #expect(relay.isCurrent(second))
    }

    /// Writes the screens as images when ZONEPAD_SNAPSHOTS names a folder, to compare with the mockup.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ZONEPAD_SNAPSHOTS"] != nil))
    func snapshots() throws {
        let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["ZONEPAD_SNAPSHOTS"]))
        let store = ConfigStore(file: folder.appending(path: "none.json"))
        let first = store.configuration.layouts[0].id
        store.edit {
            $0.link(LinkedApp(bundleID: "com.apple.Safari", name: "Safari"), to: first)
            $0.link(LinkedApp(bundleID: "invalid.example.missing", name: "Removed app"), to: first)
        }
        let model = PadModel(store: store)
        model.highlighted = 1
        let blocked = PadModel(store: store)
        blocked.problem = .needsPermission
        let menu = { (model: PadModel) in
            MenuView(model: model, setEnabled: { _ in }, allowAccess: {}, retry: {}, openSettings: {})
        }
        try save(OverlayContent(model: model), to: folder.appending(path: "overlay.png"))
        try save(menu(model), to: folder.appending(path: "menu.png"))
        try save(menu(blocked), to: folder.appending(path: "menu-permission.png"))
        try save(
            PermissionView(era: .protectionOverride, openSettings: {}, dismiss: {}),
            to: folder.appending(path: "permission.png"))
        for (name, tab, height) in [
            ("layouts", SettingsView.Tab.layouts, 940.0), ("general", .general, 1180),
        ] {
            let view = SettingsView(
                store: store, startLayout: model.layout.id, setSuspended: { _ in }, tab: tab)
            try save(
                view.frame(width: Theme.Size.settingsWindow.width, height: height),
                to: folder.appending(path: "\(name).png"))
        }
    }

    private func save(_ view: some View, to url: URL) throws {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: .aqua)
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
