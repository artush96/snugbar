import AppKit
import SwiftUI
import Testing
import ZonePadCore

@testable import ZonePad

@MainActor
struct AppTests {
    @Test func rightCommandAloneIsToldApartFromOtherModifiers() {
        #expect(ModifierKeys(flags: 0x10_0010) == ModifierKeys(flags: 0x10))
        #expect(ModifierKeys(flags: 0x10).rightCommand)
        #expect(!ModifierKeys(flags: 0x10).others)
        #expect(!ModifierKeys(flags: 0x08).rightCommand)
        for other: UInt in [0x01, 0x02, 0x04, 0x08, 0x20, 0x40, 0x2000] {
            #expect(ModifierKeys(flags: 0x10 | other).others)
        }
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

    @Test func starterLayoutHasRealSymbolsAndApps() {
        for zone in PadLayout.starter.zones {
            #expect(
                NSImage(systemSymbolName: zone.symbol, accessibilityDescription: nil) != nil, "\(zone.symbol)"
            )
            if case .openApp(let id) = zone.action {
                #expect(NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil, "\(id)")
            }
        }
    }

    @Test func missingAppIsReported() async {
        await #expect(throws: ActionFailure.appNotFound) {
            try await ActionRunner().run(.openApp(bundleID: "invalid.example.missing"))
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
        let model = PadModel(layout: .starter)
        model.highlighted = 1
        let blocked = PadModel(layout: .starter)
        blocked.problem = .needsPermission
        let menu = { (model: PadModel) in
            MenuView(model: model, setEnabled: { _ in }, allowAccess: {}, retry: {})
        }
        try save(OverlayContent(model: model), to: folder.appending(path: "overlay.png"))
        try save(menu(model), to: folder.appending(path: "menu.png"))
        try save(menu(blocked), to: folder.appending(path: "menu-permission.png"))
        try save(
            PermissionView(era: .protectionOverride, openSettings: {}, dismiss: {}),
            to: folder.appending(path: "permission.png"))
    }

    private func save(_ view: some View, to url: URL) throws {
        let host = NSHostingView(rootView: view)
        host.frame.size = host.fittingSize
        host.layoutSubtreeIfNeeded()
        let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        try #require(image.representation(using: .png, properties: [:])).write(to: url)
    }
}
