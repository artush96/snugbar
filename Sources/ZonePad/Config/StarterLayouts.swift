import Foundation
import ZonePadCore

extension Configuration {
    @MainActor static let starter: Configuration = {
        do {
            return try Configuration(layouts: [.everyday, .editing])
        } catch {
            preconditionFailure("The starter layouts must be valid")
        }
    }()
}

extension PadLayout {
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
