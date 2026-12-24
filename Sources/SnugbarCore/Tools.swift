import Foundation

/// A part of the app that exists only while its switch is on.
public enum ToolID: String, Codable, CaseIterable, Sendable {
    case keepAwake, micMute, watch, mirror, mouse
}

/// What a trackpad button can ask of a tool.
public enum ToolAction: String, Codable, CaseIterable, Sendable {
    case toggleAwake, toggleMic, toggleMirror

    public var tool: ToolID {
        switch self {
        case .toggleAwake: .keepAwake
        case .toggleMic: .micMute
        case .toggleMirror: .mirror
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
        }
    }
}
