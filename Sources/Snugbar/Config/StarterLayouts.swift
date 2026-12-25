import Foundation
import SnugbarCore

extension Configuration {
    @MainActor static let starter: Configuration = {
        do {
            var settings = AppSettings()
            // Works at once. Old settings files without it keep it off.
            settings.alwaysOn = PadLayout.controlPad.id
            return try Configuration(layouts: [.controlPad, .everyday, .editing], settings: settings)
        } catch {
            preconditionFailure("The starter layouts must be valid")
        }
    }()
}

extension PadLayout {
    /// Media buttons on top, brightness on the left, volume on the right.
    @MainActor static let controlPad = PadLayout(
        name: Strings.controlPad, style: .controls,
        zones: [
            .init(action: .media(.previous)), .init(action: .media(.playPause)), .init(action: .media(.next)),
            preset(.screenshotArea),
        ])

    @MainActor static let everyday = PadLayout(
        name: Strings.everyday,
        zones: [
            .init(action: .media(.previous)), .init(action: .media(.playPause)), .init(action: .media(.next)),
            .init(action: .media(.mute)), .init(action: .media(.volumeDown)),
            .init(action: .media(.volumeUp)),
            preset(.screenshotArea), preset(.lockScreen),
            .init(action: .openApp(bundleID: "com.apple.Safari", name: "Safari")),
            .init(action: .openApp(bundleID: "com.apple.Terminal", name: "Terminal")),
            .init(action: .openApp(bundleID: "com.apple.Notes", name: "Notes")),
            .init(action: .openApp(bundleID: "com.apple.finder", name: "Finder")),
        ])

    /// The newest copies, and the whole history in the last corner. Added from the Clipboard settings.
    @MainActor static var clips: PadLayout {
        PadLayout(
            name: Strings.clipsLayout,
            zones: (1..<PadGrid.large.zoneCount).map { Zone(action: .pasteCopy($0)) }
                + [Zone(action: .openClipboard)])
    }

    @MainActor static let editing = PadLayout(
        name: Strings.editing,
        zones: [
            preset(.undo), preset(.redo), preset(.selectAll), preset(.find),
            preset(.cut), preset(.copy), preset(.paste), preset(.save),
            preset(.newTab), preset(.closeTab), .init(action: .system(.missionControl)),
            .init(action: .system(.showDesktop)),
        ])

    @MainActor private static func preset(_ preset: ShortcutPreset) -> Zone {
        Zone(name: preset.title, symbol: preset.symbol, action: .shortcut(preset.shortcut))
    }
}
