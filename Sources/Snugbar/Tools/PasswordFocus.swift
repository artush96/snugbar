import AppKit

/// macOS shows its window for the password or the fingerprint without focus when the app that asks isn't in front. Then the
/// fingerprint sensor does nothing until the user clicks the window. This only moves the focus, and never answers.
@MainActor
enum PasswordFocus {
    private static let agents: Set<String> = [
        "com.apple.SecurityAgent", "com.apple.LocalAuthentication.UIAgent",
    ]
    private static let step = Duration.milliseconds(150)

    /// - Parameter asker: the app that will ask. Nil when probably nothing is asked.
    static func during<Result: Sendable>(
        askedBy asker: String?, _ work: @Sendable () async -> Result
    ) async -> Result {
        let before = NSWorkspace.shared.frontmostApplication
        if let asker { await bringForward(asker) }
        let watch = Task {
            var isShown = false
            while !Task.isCancelled {
                let agent = NSWorkspace.shared.runningApplications.first {
                    agents.contains($0.bundleIdentifier ?? "") && hasWindow($0.processIdentifier)
                }
                // Once for each window. The user may want to look at something else meanwhile.
                if let agent, !isShown, !agent.isActive { agent.activate() }
                isShown = agent != nil
                try? await Task.sleep(for: step)
            }
        }
        let result = await work()
        watch.cancel()
        if asker != nil, let before, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == asker {
            if before == .current {
                NSApplication.shared.activate(ignoringOtherApps: true)
            } else {
                before.activate()
            }
        }
        return result
    }

    private static func bringForward(_ id: String) async {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else {
            return
        }
        // macOS lets an app hand over the focus only while it has it.
        NSApplication.shared.activate(ignoringOtherApps: true)
        NSApplication.shared.yieldActivation(to: app)
        app.activate(from: .current)
        for _ in 0..<5 where !app.isActive { try? await Task.sleep(for: step) }
    }

    /// Only whose window it is, never its title.
    private static func hasWindow(_ process: pid_t) -> Bool {
        let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return (list as? [[String: Any]] ?? []).contains {
            $0[kCGWindowOwnerPID as String] as? pid_t == process
        }
    }
}
