import AppKit

/// Which screens show an app in full screen. macOS has no public way to ask: next to a notch, such a window is as large as one that was only
/// made as large as possible. Only the kind of the space is read, never what is in it.
enum FullScreen {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Spaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private static let kind = 4
    /// The name when all screens share their spaces.
    private static let all = "Main"

    private static let functions: (connection: Connection, spaces: Spaces)? = {
        guard
            let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
            let connection = dlsym(library, "CGSMainConnectionID"),
            let spaces = dlsym(library, "CGSCopyManagedDisplaySpaces")
        else { return nil }
        return (unsafeBitCast(connection, to: Connection.self), unsafeBitCast(spaces, to: Spaces.self))
    }()

    /// Without an answer from macOS no screen counts, so the Dock stays.
    static func isOn(_ screens: [CGDirectDisplayID]) -> [Bool] {
        let spaces = functions.flatMap { $0.spaces($0.connection())?.takeRetainedValue() as? [[String: Any]] }
        let names = screens.map { screen -> String? in
            guard let id = CGDisplayCreateUUIDFromDisplayID(screen)?.takeRetainedValue() else { return nil }
            return CFUUIDCreateString(nil, id) as String?
        }
        return read(spaces ?? [], names: names)
    }

    static func read(_ spaces: [[String: Any]], names: [String?]) -> [Bool] {
        let full = Set(
            spaces.compactMap { space -> String? in
                guard (space["Current Space"] as? [String: Any])?["type"] as? Int == kind else { return nil }
                return space["Display Identifier"] as? String
            })
        return names.map { full.contains(all) || $0.map(full.contains) == true }
    }
}
