import Foundation

/// A part of the app that exists only while its switch is on.
public enum ToolID: String, Codable, CaseIterable, Sendable {
    case keepAwake, micMute, watch, mirror, mouse, keys, uninstaller, cleaner, stats, background, archives,
        rules, torrents, notch, dock
}

extension ToolID {
    /// Those that can have an icon of their own in the menu bar. Stats always has one, and that of Mic mute comes and goes.
    public static let withOwnIcon: [ToolID] = [
        .keepAwake, .mirror, .watch, .keys, .uninstaller, .cleaner, .background, .archives, .rules,
        .torrents,
    ]
}

/// How the tools are shown in the history window.
public enum ToolLook: String, Codable, CaseIterable, Sendable {
    case apps, list
}

/// What a trackpad button can ask of a tool.
public enum ToolAction: String, Codable, CaseIterable, Sendable {
    case toggleAwake, toggleMic, toggleMirror, toggleKeys

    public var tool: ToolID {
        switch self {
        case .toggleAwake: .keepAwake
        case .toggleMic: .micMute
        case .toggleMirror: .mirror
        case .toggleKeys: .keys
        }
    }
}

extension AppSettings {
    public func isOn(_ tool: ToolID) -> Bool {
        switch tool {
        case .keepAwake: awake.isOn
        case .micMute: mic.isOn
        case .watch: watch.isOn
        case .mirror: mirror.isOn
        case .mouse: mouse.isOn
        case .keys: keys.isOn
        case .uninstaller: uninstaller.isOn
        case .cleaner: cleaner.isOn
        case .stats: stats.isOn
        case .background: background.isOn
        case .archives: archives.isOn
        case .rules: rules.isOn
        case .torrents: torrents.isOn
        case .notch: notch.isOn
        case .dock: dock.isOn
        }
    }
}
