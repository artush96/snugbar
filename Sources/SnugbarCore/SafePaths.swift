import Foundation

/// Which files Snugbar may ever move to the Trash. Everything not clearly allowed is refused.
public struct SafePaths: Sendable {
    /// In the home folder. Neither these nor anything inside.
    static let sealed = [
        ".ssh", ".gnupg", ".trash", "library/keychains", "library/mobile documents", "library/cloudstorage",
        "library/mail", "library/messages", "library/calendars", "library/contacts", "library/photos",
        "library/accounts", "library/icloud", "library/biome", "library/passes",
    ]
    /// In the home folder. Their contents may go, but not the folders themselves.
    static let kept = [
        "library/application support/mobilesync", "library/application support/mobilesync/backup",
        "library/developer/xcode", "library/developer/xcode/deriveddata", "library/developer/xcode/archives",
        "library/developer/coresimulator", "library/developer/coresimulator/devices",
        "library/containers/com.apple.mail",
    ]

    private let home: String

    /// - Parameter home: without links, as `realpath` gives it.
    public init(home: String) { self.home = home.lowercased() }

    /// - Parameter path: absolute, its folder without links. The disk doesn't tell capitals apart, so neither does this.
    public func allows(_ path: String) -> Bool {
        let path = path.lowercased()
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        guard path.hasPrefix("/"), !parts.isEmpty,
            !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
        else { return false }
        if path.hasPrefix("/applications/") {
            return path.hasSuffix(".app") && parts.count <= 3
                && !parts.dropLast().contains { $0.hasSuffix(".app") }
        }
        guard path.hasPrefix(home + "/") else { return false }
        let inHome = String(path.dropFirst(home.count + 1))
        let depth = inHome.split(separator: "/").count
        // Never something directly in the home folder or in its Library.
        guard depth >= (inHome.hasPrefix("library/") ? 3 : 2) else { return false }
        if Self.sealed.contains(where: { inHome == $0 || inHome.hasPrefix($0 + "/") }) { return false }
        return !Self.kept.contains(inHome)
    }

    /// Files outside of the home folder that Finder may move after the user gave the password: only what lies directly in
    /// one of the folders where apps leave files, and nothing of macOS.
    public func allowsWithPassword(_ path: String) -> Bool {
        if allows(path) { return true }
        let path = path.lowercased()
        let name = (path as NSString).lastPathComponent
        guard !name.isEmpty, name != ".", name != "..", !name.hasPrefix("com.apple."), !name.hasPrefix("."),
            !["apple", "byhost", "crashreporter", "diagnosticreports"].contains(name)
        else { return false }
        return LibraryPlace.allCases.contains {
            $0.isSystem && path == $0.folder.lowercased() + "/" + name
        }
    }

    /// In the home folder. macOS made them, and apps expect them.
    private static let standard: Set<String> = [
        "library", "desktop", "documents", "downloads", "movies", "music", "pictures", "public",
        "applications", "sites",
    ]
    private static let cloud = "library/mobile documents/com~apple~clouddocs/"

    /// One file that the user dragged to the Trash with their own hand. More than a tool may choose by itself: also what lies directly
    /// in the home folder, in iCloud Drive or on another disk.
    public func allowsByHand(_ path: String) -> Bool {
        if allows(path) { return true }
        let path = path.lowercased()
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        guard path.hasPrefix("/"), !parts.contains(where: { $0.isEmpty || $0.hasPrefix(".") }) else {
            return false
        }
        if path.hasPrefix("/volumes/") { return parts.count >= 3 }
        guard path.hasPrefix(home + "/") else { return false }
        let inHome = String(path.dropFirst(home.count + 1))
        if inHome.hasPrefix(Self.cloud) { return true }
        return !inHome.contains("/") && !Self.standard.contains(inHome)
    }

    public static func isInside(_ path: String, _ folder: String) -> Bool {
        let path = path.lowercased()
        let folder = folder.lowercased()
        return path == folder || path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")
    }
}
