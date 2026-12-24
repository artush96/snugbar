import Foundation

/// What is known about an app. Kept, because a deleted app can't be asked any more.
public struct AppIdentity: Codable, Equatable, Sendable {
    public let bundleID: String
    public let name: String
    public let path: String
    /// Folders shared between apps of one maker.
    public let groups: [String]

    public init(bundleID: String, name: String, path: String, groups: [String] = []) {
        self.bundleID = bundleID
        self.name = name
        self.path = path
        self.groups = groups
    }
}

/// Where apps leave files.
public enum LibraryPlace: CaseIterable, Sendable {
    case support, caches, containers, groupContainers, preferences, savedState, webStorage, webKit, logs,
        cookies,
        scripts, agents, systemSupport, systemCaches, systemAgents, systemDaemons, systemHelpers

    /// In the home folder, unless it starts with a slash.
    public var folder: String {
        switch self {
        case .support: "Library/Application Support"
        case .caches: "Library/Caches"
        case .containers: "Library/Containers"
        case .groupContainers: "Library/Group Containers"
        case .preferences: "Library/Preferences"
        case .savedState: "Library/Saved Application State"
        case .webStorage: "Library/HTTPStorages"
        case .webKit: "Library/WebKit"
        case .logs: "Library/Logs"
        case .cookies: "Library/Cookies"
        case .scripts: "Library/Application Scripts"
        case .agents: "Library/LaunchAgents"
        case .systemSupport: "/Library/Application Support"
        case .systemCaches: "/Library/Caches"
        case .systemAgents: "/Library/LaunchAgents"
        case .systemDaemons: "/Library/LaunchDaemons"
        case .systemHelpers: "/Library/PrivilegedHelperTools"
        }
    }

    /// These belong to macOS' side of the disk, so changing them needs the password.
    public var isSystem: Bool { folder.hasPrefix("/") }
    /// Here apps also use their plain name. Elsewhere it is always their ID.
    var hasPlainNames: Bool {
        switch self {
        case .support, .caches, .logs, .systemSupport, .systemCaches: true
        default: false
        }
    }
    /// macOS asks before one app looks inside another's folder here.
    public var isPrivate: Bool { self == .containers || self == .groupContainers }
}

public struct Leftover: Equatable, Sendable {
    public enum Certainty: Int, Comparable, CaseIterable, Sendable {
        case sure, probable, shared
        public static func < (one: Self, other: Self) -> Bool { one.rawValue < other.rawValue }
    }
    public enum Reason: Sendable { case itsID, itsPart, itsGroup, itsName, maker }

    public let certainty: Certainty
    public let reason: Reason

    public init(certainty: Certainty, reason: Reason) {
        self.certainty = certainty
        self.reason = reason
    }
}

public enum LeftoverRules {
    /// Parts of an ID that say nothing about the maker.
    private static let hosts: Set = ["github", "gitlab", "google", "electron", "apple", "microsoft", "adobe"]
    private static let endings = [".plist", ".savedstate", ".binarycookies"]

    /// - Parameters:
    ///   - entry: the name of a file or folder in `place`.
    ///   - others: every other app that is still installed.
    /// - Returns: nil when nothing connects it to the app.
    public static func match(
        _ entry: String, in place: LibraryPlace, of app: AppIdentity, others: [AppIdentity]
    ) -> Leftover? {
        let id = app.bundleID.lowercased()
        guard !id.isEmpty, !id.hasPrefix("com.apple."), !entry.hasPrefix(".") else { return nil }
        let isCopyLeft = others.contains { $0.bundleID.lowercased() == id }
        func found(_ certainty: Leftover.Certainty, _ reason: Leftover.Reason) -> Leftover {
            Leftover(certainty: isCopyLeft ? .shared : certainty, reason: reason)
        }

        if place == .groupContainers, app.groups.contains(where: { $0.lowercased() == entry.lowercased() }) {
            let isShared = others.contains { $0.groups.contains { $0.lowercased() == entry.lowercased() } }
            return found(isShared ? .shared : .sure, .itsGroup)
        }
        let name = plainID(entry)
        if name == id { return found(id.contains(".") ? .sure : .probable, .itsID) }
        if id.contains("."), name.hasPrefix(id + ".") {
            // "com.maker.app.pro" can be another app, and not a part of "com.maker.app".
            let isOthers = others.contains {
                let other = $0.bundleID.lowercased()
                return other.count > id.count && (name == other || name.hasPrefix(other + "."))
            }
            if isOthers { return nil }
            return found(id.split(separator: ".").count >= 3 ? .sure : .probable, .itsPart)
        }
        guard place.hasPlainNames else { return nil }
        if entry.lowercased() == app.name.lowercased() {
            let isShared = others.contains {
                $0.name.lowercased() == entry.lowercased() || maker($0.bundleID) == entry.lowercased()
            }
            return found(isShared ? .shared : .probable, .itsName)
        }
        if let maker = maker(app.bundleID), maker == entry.lowercased() {
            let isShared = others.contains { self.maker($0.bundleID) == maker }
            return found(isShared || hosts.contains(maker) ? .shared : .probable, .maker)
        }
        return nil
    }

    static func maker(_ bundleID: String) -> String? {
        let parts = bundleID.lowercased().split(separator: ".")
        return parts.count >= 3 && parts[1].count >= 3 ? String(parts[1]) : nil
    }

    /// Without the ending of the file, the maker's team and "group.".
    static func plainID(_ entry: String) -> String {
        var name = entry
        if let dot = name.firstIndex(of: "."), name.distance(from: name.startIndex, to: dot) == 10,
            name[..<dot].allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) })
        {
            name = String(name[name.index(after: dot)...])
        }
        name = name.lowercased()
        for ending in endings where name.hasSuffix(ending) { name.removeLast(ending.count) }
        return name.hasPrefix("group.") ? String(name.dropFirst(6)) : name
    }
}
