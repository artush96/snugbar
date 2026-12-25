import AppKit

/// A new version that was opened while an older copy runs. It takes its place and does nothing else.
@MainActor
final class UpdateRun: NSObject, NSApplicationDelegate {
    /// The user already agreed, in the settings of the running one.
    static let agreed = "--update"
    /// For the new version in its place, which must not take the one that updates for an older one.
    static let done = "--updated"
    /// The update didn't work, and this is the version from before.
    static let unchanged = "--unchanged"
    private static let longestQuit = 12.0
    /// A version that lasts this long has started.
    private static let proof: Duration = .seconds(3)

    private let running: NSRunningApplication
    private let old: URL
    private let files = HandoverFiles()

    init(running: NSRunningApplication, old: URL) {
        self.running = running
        self.old = old
    }

    /// Nil when Snugbar should simply start.
    static func ifNeeded() -> UpdateRun? {
        guard !CommandLine.arguments.contains(done), !CommandLine.arguments.contains(unchanged),
            let id = Bundle.main.bundleIdentifier
        else { return nil }
        let own = Bundle.main.bundleURL.standardizedFileURL
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) {
            guard app.processIdentifier != getpid(), !app.isTerminated,
                let place = app.bundleURL?.standardizedFileURL, place != own
            else { continue }
            return UpdateRun(running: app, old: place)
        }
        return nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task {
            if CommandLine.arguments.contains(Self.agreed) || ask() {
                do throws(UpdateFailure) { try await update() } catch { tell(error) }
            }
            // It came out of a zip or a disk image, and its copy is in place now.
            let package = UpdatePackage()
            if package.holds(Bundle.main.bundleURL) { package.removeFolder() }
            NSApplication.shared.terminate(nil)
        }
    }

    private func ask() -> Bool {
        let alert = NSAlert()
        alert.messageText = Strings.updateAsk(AppVersion.name)
        alert.informativeText = Strings.updateNote(
            from: AppVersion.version(of: old), to: AppVersion.current, built: AppVersion.built)
        alert.addButton(withTitle: Strings.update)
        alert.addButton(withTitle: Strings.notNow)
        return show(alert) == .alertFirstButtonReturn
    }

    private func tell(_ failure: UpdateFailure) {
        let alert = NSAlert()
        alert.messageText = Strings.updateFailed
        alert.informativeText = Strings.text(of: failure)
        _ = show(alert)
    }

    private func show(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApplication.shared.activate(ignoringOtherApps: true)
        alert.window.level = .floating
        return alert.runModal()
    }

    private func update() async throws(UpdateFailure) {
        let update = AppUpdate(new: Bundle.main.bundleURL, old: old)
        let prepared = try await Task.detached { () -> Result<AppUpdate.Prepared, UpdateFailure> in
            do throws(UpdateFailure) { return .success(try update.prepare()) } catch {
                return .failure(error)
            }
        }.value.get()
        // Without this the old one only quits as usual, which is fine too.
        try? files.ask()
        guard await quit() else {
            files.clear()
            prepared.clear()
            throw .didNotQuit
        }
        do throws(UpdateFailure) { try prepared.swap() } catch {
            _ = await open(Self.unchanged)
            prepared.clear()
            throw error
        }
        if await open(Self.done) { return prepared.clear() }
        // Only when it could be put back may the other one go.
        if (try? prepared.swap()) != nil {
            _ = await open(Self.unchanged)
            prepared.clear()
        }
        throw .didNotStart
    }

    private func quit() async -> Bool {
        let id = running.processIdentifier
        guard let start = ProgramEnd.startOf(id) else { return true }
        guard running.terminate() else { return false }
        let end = Date.now.addingTimeInterval(Self.longestQuit)
        while ProgramEnd.startOf(id) == start {
            guard Date.now < end else { return false }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return true
    }

    /// - Returns: false when it didn't start or ended at once.
    private func open(_ argument: String) async -> Bool {
        LSRegisterURL(old as CFURL, true)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.arguments = [argument]
        configuration.activates = false
        configuration.createsNewApplicationInstance = true
        guard let app = try? await NSWorkspace.shared.openApplication(at: old, configuration: configuration)
        else { return false }
        try? await Task.sleep(for: Self.proof)
        return !app.isTerminated
    }
}
