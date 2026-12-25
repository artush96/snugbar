import AppKit

/// Asks Finder to move files to the Trash. Finder may move what macOS keeps from other apps, such as the folders in
/// Containers, and shows macOS' own password window for files of the system. Snugbar never sees that password.
enum FinderTrash {
    enum Answer: Sendable {
        /// Finder was asked. What really moved shows only a look at the disk.
        case asked
        /// The user doesn't let Snugbar use Finder.
        case notAllowed
    }

    private static let finder = "com.apple.finder"
    private static let tool = URL(filePath: "/usr/bin/osascript")
    /// The paths come as arguments, so a name can never become a part of the script.
    private static let script = """
        on run argv
            set targets to {}
            repeat with one in argv
                set end of targets to POSIX file (contents of one)
            end repeat
            with timeout of 600 seconds
                tell application id "com.apple.finder" to delete targets
            end timeout
        end run
        """

    /// Call only after the user pressed a button: the first time, macOS asks whether Snugbar may use Finder.
    static func move(_ paths: [String]) async -> Answer {
        let status = await Task.detached { () -> OSStatus in
            let target = NSAppleEventDescriptor(bundleIdentifier: finder)
            guard let address = target.aeDesc else { return OSStatus(procNotFound) }
            return AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, true)
        }.value
        if status == OSStatus(errAEEventNotPermitted) { return .notAllowed }
        // The password window may stay open for a while.
        _ = await CommandTool.run(tool, ["-e", script] + paths, timeout: .seconds(620))
        return .asked
    }
}
