import Foundation

/// A part of the app that exists only while its switch is on.
public enum ToolID: String, Codable, CaseIterable, Sendable {
    case keepAwake
}

/// What a trackpad button can ask of a tool.
public enum ToolAction: String, Codable, CaseIterable, Sendable {
    case toggleAwake

    public var tool: ToolID {
        switch self {
        case .toggleAwake: .keepAwake
        }
    }
}

extension AppSettings {
    public func isOn(_ tool: ToolID) -> Bool {
        switch tool {
        case .keepAwake: awake.isOn
        }
    }
}
