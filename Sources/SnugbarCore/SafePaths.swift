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

    public static func isInside(_ path: String, _ folder: String) -> Bool {
        let path = path.lowercased()
        let folder = folder.lowercased()
        return path == folder || path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")
    }
}
