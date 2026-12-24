import Foundation

public enum ZoneAction: Codable, Equatable, Sendable {
    case openApp(bundleID: String, name: String)
    case openFile(path: String)
    case openLink(URL)
    case shortcut(Shortcut)
    case media(MediaKey)
    case system(SystemAction)
    case runShortcut(id: String, name: String)
    case goToLayout(UUID)
    case openClipboard
    /// 1 is the newest copy in the clipboard history.
    case pasteCopy(Int)
    case tool(ToolAction)
    /// Runs one after the other. A failure stops the rest.
    case sequence([ZoneAction])

    public static let maxSteps = 10
    public static let copyNumbers = 1...PadLayout.capacity

    /// Whether this can be part of a sequence.
    public var canBeStep: Bool {
        switch self {
        case .goToLayout, .sequence: false
        default: isAllowed
        }
    }

    /// False for anything a file may contain but Snugbar must not run.
    var isAllowed: Bool {
        switch self {
        case .openLink(let url): WebLink.isAllowed(url)
        case .pasteCopy(let number): Self.copyNumbers.contains(number)
        case .sequence(let steps):
            !steps.isEmpty && steps.count <= Self.maxSteps && steps.allSatisfy(\.canBeStep)
        default: true
        }
    }
}

extension ZoneAction {
    /// Whether a copy from the clipboard history is pasted, also as one of several steps.
    public var pastesCopy: Bool {
        switch self {
        case .pasteCopy: true
        case .sequence(let steps): steps.contains(where: \.pastesCopy)
        default: false
        }
    }
}

public struct Shortcut: Codable, Equatable, Sendable {
    public struct Modifiers: OptionSet, Codable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let command = Modifiers(rawValue: 1 << 0)
        public static let shift = Modifiers(rawValue: 1 << 1)
        public static let option = Modifiers(rawValue: 1 << 2)
        public static let control = Modifiers(rawValue: 1 << 3)
    }

    /// Virtual key code: the key's position on the keyboard, not its letter.
    public let keyCode: UInt16
    public let modifiers: Modifiers

    public init(keyCode: UInt16, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }
}

public enum MediaKey: String, Codable, CaseIterable, Sendable {
    case previous, playPause, next, volumeDown, volumeUp, mute, brightnessDown, brightnessUp
    case keyboardDown, keyboardUp
}

public enum SystemAction: String, Codable, CaseIterable, Sendable {
    case missionControl, appWindows, showDesktop
}

/// Web addresses only, so a layout can't trigger other apps' private link types.
public enum WebLink {
    public static func parse(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 2000 else { return nil }
        let full = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: full), isAllowed(url) else { return nil }
        return url
    }

    public static func isAllowed(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), let host = url.host() else { return false }
        return ["http", "https"].contains(scheme) && !host.isEmpty
    }
}
