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
        guard await isAllowed() else { return .notAllowed }
        // The password window may stay open for a while.
        let asker = paths.contains(where: needsPassword) ? finder : nil
        _ = await PasswordFocus.during(askedBy: asker) {
            await CommandTool.run(tool, ["-e", script] + paths, timeout: .seconds(620))
        }
        return .asked
    }

    /// Whether macOS will probably ask who the user is: the file or its folder belongs to someone else.
    static func needsPassword(_ path: String) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0 else { return false }
        return info.st_uid != getuid() || access((path as NSString).deletingLastPathComponent, W_OK) != 0
    }

    /// Deletes everything in the Trash for good. Only after the user said yes to exactly that.
    static func empty() async -> Answer {
        guard await isAllowed() else { return .notAllowed }
        let script = """
            with timeout of 600 seconds
                tell application id "com.apple.finder" to empty trash
            end timeout
            """
        _ = await PasswordFocus.during(askedBy: nil) {
            await CommandTool.run(tool, ["-e", script], timeout: .seconds(620))
        }
        return .asked
    }

    static func open() {
        NSWorkspace.shared.open(URL.homeDirectory.appending(path: ".Trash"))
    }

    /// Only the entry of the folder itself is looked at. What is in it would need more rights.
    static func isFull(_ folder: String = Files.home + "/.Trash") -> Bool {
        var info = stat()
        guard lstat(folder, &info) == 0 else { return false }
        // A folder counts itself twice, and then what is in it. Finder's own notes are no file of the user.
        var notes = stat()
        return Int(info.st_nlink) - 2 > (lstat(folder + "/.DS_Store", &notes) == 0 ? 1 : 0)
    }

    private static func isAllowed() async -> Bool {
        let status = await Task.detached { () -> OSStatus in
            let target = NSAppleEventDescriptor(bundleIdentifier: finder)
            guard let address = target.aeDesc else { return OSStatus(procNotFound) }
            return AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, true)
        }.value
        return status != OSStatus(errAEEventNotPermitted)
    }
}
