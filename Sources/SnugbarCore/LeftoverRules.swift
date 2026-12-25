import Foundation

/// What is known about an app. Kept, because a deleted app can't be asked any more.
public struct AppIdentity: Codable, Equatable, Sendable {
    public let bundleID: String
    public let name: String
    public let path: String
    /// Folders shared between apps of one maker.
    public let groups: [String]
    /// The IDs of the helpers and extensions inside the app.
    public let parts: [String]
    /// What else it calls itself, such as the name of its program.
    public let otherNames: [String]

    public init(
        bundleID: String, name: String, path: String, groups: [String] = [], parts: [String] = [],
        otherNames: [String] = []
    ) {
        self.bundleID = bundleID
        self.name = name
        self.path = path
        self.groups = groups
        self.parts = parts
        self.otherNames = otherNames
    }

    /// Lists saved by an older version have no parts.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        bundleID = try values.decode(String.self, forKey: .bundleID)
        name = try values.decode(String.self, forKey: .name)
        path = try values.decode(String.self, forKey: .path)
        groups = try values.decode([String].self, forKey: .groups)
        parts = (try? values.decode([String].self, forKey: .parts)) ?? []
        otherNames = (try? values.decode([String].self, forKey: .otherNames)) ?? []
    }
}

/// Where apps leave files.
public enum LibraryPlace: CaseIterable, Sendable {
    case support, caches, containers, groupContainers, preferences, hostPreferences, syncedPreferences,
        savedState,
        webStorage, webKit, logs, crashReports, crashLists, recents, cookies, scripts, agents, autosave,
        services,
        savers, panes, quickLook, webPlugins, config, dotCache, dotShare, dotState
    case crashlytics, plausible, sentry
    case shared, systemSupport, systemCaches, systemLogs, systemCrashReports, systemPreferences, systemAgents,
        systemDaemons, systemHelpers, systemSavers, systemPanes, systemQuickLook, systemWebPlugins, receipts

    /// In the home folder, unless it starts with a slash.
    public var folder: String {
        switch self {
        case .support: "Library/Application Support"
        case .caches: "Library/Caches"
        case .containers: "Library/Containers"
        case .groupContainers: "Library/Group Containers"
        case .preferences: "Library/Preferences"
        case .hostPreferences: "Library/Preferences/ByHost"
        case .syncedPreferences: "Library/SyncedPreferences"
        case .savedState: "Library/Saved Application State"
        case .webStorage: "Library/HTTPStorages"
        case .webKit: "Library/WebKit"
        case .logs: "Library/Logs"
        case .crashReports: "Library/Logs/DiagnosticReports"
        case .crashLists: "Library/Application Support/CrashReporter"
        case .recents:
            "Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments"
        case .cookies: "Library/Cookies"
        case .scripts: "Library/Application Scripts"
        case .agents: "Library/LaunchAgents"
        case .autosave: "Library/Autosave Information"
        case .services: "Library/Services"
        case .savers: "Library/Screen Savers"
        case .panes: "Library/PreferencePanes"
        case .quickLook: "Library/QuickLook"
        case .webPlugins: "Library/Internet Plug-Ins"
        case .config: ".config"
        case .dotCache: ".cache"
        case .dotShare: ".local/share"
        case .dotState: ".local/state"
        case .crashlytics: "Library/Caches/com.crashlytics.data"
        case .plausible: "Library/Caches/com.plausiblelabs.crashreporter.data"
        case .sentry: "Library/Caches/SentryCrash"
        case .shared: "/Users/Shared"
        case .systemSupport: "/Library/Application Support"
        case .systemCaches: "/Library/Caches"
        case .systemLogs: "/Library/Logs"
        case .systemCrashReports: "/Library/Logs/DiagnosticReports"
        case .systemPreferences: "/Library/Preferences"
        case .systemAgents: "/Library/LaunchAgents"
        case .systemDaemons: "/Library/LaunchDaemons"
        case .systemHelpers: "/Library/PrivilegedHelperTools"
        case .systemSavers: "/Library/Screen Savers"
        case .systemPanes: "/Library/PreferencePanes"
        case .systemQuickLook: "/Library/QuickLook"
        case .systemWebPlugins: "/Library/Internet Plug-Ins"
        case .receipts: "/private/var/db/receipts"
        }
    }

    /// These belong to macOS' side of the disk, so changing them needs the password.
    public var isSystem: Bool { folder.hasPrefix("/") }
    /// Here files always carry the ID. Elsewhere apps also use their plain name.
    var hasOnlyIDs: Bool {
        switch self {
        case .containers, .groupContainers, .webStorage, .cookies, .scripts, .recents, .receipts: true
        default: false
        }
    }
    /// The name is followed by the time of the crash.
    var isCrashReports: Bool { self == .crashReports || self == .systemCrashReports || self == .crashLists }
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
    private static let hosts: Set = [
        "github", "gitlab", "google", "electron", "apple", "microsoft", "adobe", "todesktop", "sourceforge",
        "googlecode", "setapp",
    ]
    private static let endings = [
        ".plist", ".savedstate", ".binarycookies", ".sfl", ".sfl2", ".sfl3", ".sfl4", ".bom", ".log", ".db",
        ".saver", ".prefpane", ".qlgenerator", ".plugin", ".xml", ".lockfile",
    ]
    /// What apps add to their own name for a second folder.
    private static let additions = [
        "updater", "desktopupdater", "desktop", "app", "electron", "electronupdater", "helper", "mac",
        "macos", "data",
        "nightly", "browser", "standalone",
    ]
    /// So common that a folder with this name says nothing.
    static let plainWords: Set = [
        "app", "apps", "mac", "macos", "desktop", "data", "helper", "updater", "electron", "browser", "agent",
        "client",
        "server", "player", "editor", "launcher", "main", "free", "pro", "lite", "beta", "cache", "caches",
        "logs",
        "config", "settings", "backup", "support", "studio", "standalone", "java", "python", "node", "git",
    ]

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
        guard !name.contains("com.apple.") else { return nil }
        if name == id { return found(id.contains(".") ? .sure : .probable, .itsID) }
        let owner = others.contains { other in
            ([other.bundleID] + other.parts).contains {
                let other = $0.lowercased()
                return other.count > id.count && other.contains(".")
                    && (name == other || extends(name, other))
            }
        }
        // "com.maker.app.pro" can be another app, and not a part of "com.maker.app".
        if owner { return nil }
        if id.contains("."), extends(name, id) {
            return found(id.split(separator: ".").count >= 3 ? .sure : .probable, .itsPart)
        }
        for part in app.parts.map({ $0.lowercased() })
        where part.split(separator: ".").count >= 3 && !part.hasPrefix("com.apple.") {
            // Frameworks such as the one for updates have the same ID in every app that uses them.
            if name == part || extends(name, part) {
                let isShared = others.contains { $0.parts.contains { $0.lowercased() == part } }
                return found(isShared ? .shared : .sure, .itsPart)
            }
        }
        let names = ([app.name] + app.otherNames).map(squeezed).filter { !$0.isEmpty }
        if place.isCrashReports {
            let start = squeezed(entry.prefix { $0 != "_" && $0 != "-" })
            return start.count >= 4 && names.contains(start) && !isOthers(start, others)
                ? found(.sure, .itsName) : nil
        }
        // The same maker and the name of the app, such as "com.maker.DrawUpdater" for "com.maker.app.draw".
        let own = squeezed(id.split(separator: ".").last.map(String.init) ?? "")
        if name.contains("."), let start = makerStart(id), name.hasPrefix(start + ".") {
            let rest = squeezed(String(name.dropFirst(start.count + 1)))
            if (names + [own]).contains(where: {
                $0.count >= 4 && !plainWords.contains($0) && rest.hasPrefix($0)
            }) {
                return found(.probable, .itsPart)
            }
        }
        guard !place.hasOnlyIDs else { return nil }
        let folder = squeezed(name)
        guard !folder.isEmpty else { return nil }
        if names.contains(where: { isSame(folder, $0) })
            || own.count >= 4 && !plainWords.contains(own) && isSame(folder, own)
        {
            return found(isOthers(folder, others) ? .shared : .probable, .itsName)
        }
        if let maker = maker(app.bundleID), squeezed(maker) == folder {
            let isShared = others.contains { self.maker($0.bundleID) == maker }
            return found(isShared || hosts.contains(maker) ? .shared : .probable, .maker)
        }
        return nil
    }

    /// Whether a name begins with an ID and then goes on with something of its own.
    static func extends(_ name: String, _ id: String) -> Bool {
        guard name.hasPrefix(id), let next = name.dropFirst(id.count).first else { return false }
        return next == "." || next == "-" || next == "_" || next == " "
    }

    private static func isSame(_ folder: String, _ name: String) -> Bool {
        if folder == name { return true }
        guard name.count >= 4, !plainWords.contains(name) else { return false }
        if folder.hasPrefix(name) {
            let rest = folder.dropFirst(name.count)
            return additions.contains(String(rest)) || rest.allSatisfy(\.isNumber)
        }
        // "Draw 12" and "Draw Desktop" for a folder named "Draw".
        guard name.hasPrefix(folder), folder.count >= 4, !plainWords.contains(folder) else { return false }
        let rest = name.dropFirst(folder.count)
        return additions.contains(String(rest)) || rest.allSatisfy(\.isNumber)
    }

    private static func isOthers(_ folder: String, _ others: [AppIdentity]) -> Bool {
        others.contains { other in
            ([other.name] + other.otherNames).contains { squeezed($0) == folder }
                || maker(other.bundleID).map(squeezed) == folder
        }
    }

    /// Only letters and numbers: "Threat Dragon" and "threat-dragon" are the same.
    static func squeezed(_ name: some StringProtocol) -> String {
        String(name.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    /// "com.maker" of "com.maker.app". Nil when many makers share it.
    static func makerStart(_ id: String) -> String? {
        guard let maker = maker(id), !hosts.contains(maker) else { return nil }
        return id.split(separator: ".").prefix(2).joined(separator: ".")
    }

    static func maker(_ bundleID: String) -> String? {
        let parts = bundleID.lowercased().split(separator: ".")
        return parts.count >= 3 && parts[1].count >= 3 ? String(parts[1]) : nil
    }

    /// Without the ending of the file, the maker's team and "group.".
    public static func plainID(_ entry: String, keepsCase: Bool = false) -> String {
        var name = entry
        if let dot = name.firstIndex(of: "."), name.distance(from: name.startIndex, to: dot) == 10,
            name[..<dot].allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) })
        {
            name = String(name[name.index(after: dot)...])
        }
        if !keepsCase { name = name.lowercased() }
        for ending in endings where name.lowercased().hasSuffix(ending) {
            name.removeLast(ending.count)
            break
        }
        return name.lowercased().hasPrefix("group.") ? String(name.dropFirst(6)) : name
    }
}
