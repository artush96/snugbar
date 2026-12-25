import AppKit
import Darwin

/// Ends another program, after the user agreed.
@MainActor
enum ProgramEnd {
    /// Ending these would log the user out, or end Snugbar.
    private static let protected: Set<String> = ["loginwindow", "launchd", "WindowServer"]

    static func isAllowed(_ app: BusyApp) -> Bool {
        app.id > 1 && app.id != getpid() && !protected.contains(app.name)
    }

    static func ask(_ app: BusyApp) {
        guard isAllowed(app), let start = startOf(app.id) else { return }
        // After the window of the numbers has let go of the click.
        Task {
            let alert = NSAlert()
            alert.messageText = Strings.quitAsk(app.name)
            alert.informativeText = Strings.quitNote
            alert.addButton(withTitle: Strings.quitProgram(app.name))
            alert.addButton(withTitle: Strings.cancel)
            alert.addButton(withTitle: Strings.forceQuit).hasDestructiveAction = true
            NSApplication.shared.activate(ignoringOtherApps: true)
            alert.window.level = .floating
            let answer = alert.runModal()
            guard answer != .alertSecondButtonReturn else { return }
            if !end(app.id, started: start, byForce: answer == .alertThirdButtonReturn) {
                let failed = NSAlert()
                failed.messageText = Strings.quitFailed(app.name)
                failed.runModal()
            }
        }
    }

    /// - Parameter started: a number can belong to another program by now. Then nothing is ended.
    /// - Returns: false when macOS refused. A program that is already gone counts as ended.
    static func end(_ id: Int32, started: UInt64, byForce: Bool) -> Bool {
        guard startOf(id) == started else { return true }
        if let app = NSRunningApplication(processIdentifier: id) {
            return byForce ? app.forceTerminate() : app.terminate()
        }
        return kill(id, byForce ? SIGKILL : SIGTERM) == 0 || errno == ESRCH
    }

    /// Nil for programs that aren't the user's.
    static func startOf(_ id: Int32) -> UInt64? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(id, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_uid == getuid() else {
            return nil
        }
        return info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec
    }
}
