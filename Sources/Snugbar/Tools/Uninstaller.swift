import AppKit
import Observation
import SnugbarCore

/// Removes an app together with its files, and offers the files of apps that were deleted in another way.
@MainActor
@Observable
final class Uninstaller: Tool {
    struct Review: Equatable {
        let app: AppIdentity
        var files: [LeftoverFile]
        var chosen: Set<String>
        var size: Int64 { files.filter { chosen.contains($0.id) }.reduce(0) { $0 + ($1.size ?? 0) } }
    }

    enum Outcome: Equatable {
        case removed(Int, Int64)
        case stillRunning(String)
        /// Some stayed. The paths of those that macOS or our rules protect.
        case stayed([String])
        case notAllBack
    }

    /// What the tool needs from the Mac. Tests replace it.
    struct Surroundings {
        var folders = LeftoverFinder.appFolders
        var home = Files.home
        var root = ""
        /// Updates delete an app and add the new one within seconds.
        var patience = Duration.seconds(60)
        var hasFullAccess: @Sendable () -> Bool = { Files.hasFullAccess }
        var isElsewhere: @MainActor (AppIdentity) -> Bool = Uninstaller.isElsewhere
        var quit: @MainActor (String) async -> Bool = Uninstaller.quit
        var launchctl = Launchctl.live
        var trash: RemovedFiles.Trash = RemovedFiles.moveToTrash
        var folder = ConfigStore.defaultFile.deletingLastPathComponent().appending(path: "Uninstaller")
        /// Tests take the offer here.
        var offer: (@MainActor (AppIdentity, Int, Int64) -> Void)?
    }

    private(set) var apps: [AppIdentity] = []
    private(set) var review: Review?
    private(set) var isWorking = false
    private(set) var outcome: Outcome?
    let removed: RemovedFiles

    @ObservationIgnored private let settings: ConfigStore
    @ObservationIgnored private let around: Surroundings
    @ObservationIgnored private let openPage: () -> Void
    @ObservationIgnored private let watcher = FolderWatcher()
    @ObservationIgnored private let panel = OfferPanel()
    /// Apps that disappeared a moment ago, until it is clear whether they come back.
    @ObservationIgnored private var missing: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var waiting: [String: AppIdentity] = [:]
    @ObservationIgnored private var saved: [AppIdentity] = []
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var looking: Task<Void, Never>?
    @ObservationIgnored private var isWatching = false
    @ObservationIgnored var isSuspended = false

    private var indexFile: URL { around.folder.appending(path: "apps.json") }

    /// - Parameter openPage: shows this tool's page.
    init(settings: ConfigStore, around: Surroundings = Surroundings(), openPage: @escaping () -> Void = {}) {
        self.settings = settings
        self.around = around
        self.openPage = openPage
        removed = RemovedFiles(
            file: around.folder.appending(path: "removed.json"), home: around.home, trash: around.trash)
        if let data = try? Data(contentsOf: indexFile),
            let known = try? JSONDecoder().decode([AppIdentity].self, from: data)
        {
            apps = known
            saved = known
        }
    }

    private var options: UninstallerSettings { settings.settings.uninstaller }

    func run(_ action: ToolAction) throws(ActionFailure) {}

    func settingsChanged() {
        guard options.notices != isWatching else { return }
        isWatching = options.notices
        if isWatching {
            watcher.start(around.folders.map { URL(filePath: $0) }) { [weak self] in self?.look() }
            // Also finds what was deleted while Snugbar was not running.
            look()
        } else {
            watcher.stop()
            for task in missing.values { task.cancel() }
            missing = [:]
            waiting = [:]
        }
    }

    func stop() {
        watcher.stop()
        for task in missing.values { task.cancel() }
        missing = [:]
        work?.cancel()
        looking?.cancel()
        panel.close()
    }

    func forget() {
        removed.forget()
        try? FileManager.default.removeItem(at: around.folder)
    }

    // MARK: Apps

    /// Reads the installed apps again.
    func look() {
        looking?.cancel()
        looking = Task { [weak self, around] in
            let found = await Task.detached(priority: .utility) {
                LeftoverFinder.apps(in: around.folders)
            }.value
            guard !Task.isCancelled else { return }
            self?.compare(with: found)
        }
    }

    private func compare(with found: [AppIdentity]) {
        let present = Set(found.map(\.bundleID))
        for id in present { settle(id) }
        for app in apps where !present.contains(app.bundleID) && missing[app.bundleID] == nil && isWatching {
            waiting[app.bundleID] = app
            missing[app.bundleID] = Task { [weak self, around] in
                try? await Task.sleep(for: around.patience)
                guard !Task.isCancelled else { return }
                await self?.offer(app)
            }
        }
        if found != apps { apps = found }
        saveIndex()
    }

    private func settle(_ id: String) {
        waiting[id] = nil
        missing.removeValue(forKey: id)?.cancel()
    }

    /// Apps still in question stay in the file, so a restart doesn't lose them.
    private func saveIndex() {
        let all = apps + waiting.values.sorted { $0.bundleID < $1.bundleID }
        guard all != saved else { return }
        saved = all
        do {
            try Files.writePrivately(JSONEncoder().encode(all), to: indexFile)
        } catch {
            Log.config.error(
                "The list of apps was not saved: \(error.localizedDescription, privacy: .private)")
        }
    }

    private func offer(_ app: AppIdentity) async {
        defer {
            waiting[app.bundleID] = nil
            missing[app.bundleID] = nil
            saveIndex()
        }
        guard !around.isElsewhere(app), !options.excludedApps.contains(where: { $0.bundleID == app.bundleID })
        else { return }
        let files = await find(app).filter { $0.certainty != .shared && !$0.isSystem }
        guard !Task.isCancelled, !files.isEmpty else { return }
        let size = files.reduce(0) { $0 + ($1.size ?? 0) }
        if let offer = around.offer { return offer(app, files.count, size) }
        panel.show(
            Strings.appWasRemoved(app.name), note: Strings.filesStayed(files.count, size),
            symbol: "shippingbox", button: Strings.look
        ) { [weak self] in
            self?.open(app)
            self?.openPage()
        }
    }

    private func find(_ app: AppIdentity) async -> [LeftoverFile] {
        let others = apps.filter { $0.path != app.path }
        return await Task.detached(priority: .userInitiated) { [around] in
            LeftoverFinder.files(
                of: app, others: others, home: around.home, root: around.root,
                canLookInside: around.hasFullAccess())
        }.value
    }

    // MARK: Review

    /// Shows what belongs to the app. Removes nothing.
    func open(_ app: AppIdentity) {
        work?.cancel()
        outcome = nil
        review = nil
        isWorking = true
        work = Task { [weak self] in
            guard let files = await self?.find(app), !Task.isCancelled, let self else { return }
            self.isWorking = false
            self.review = Review(
                app: app, files: files,
                chosen: Set(files.filter { $0.certainty == .sure && !$0.isSystem }.map(\.id)))
        }
    }

    /// For an app that the user dropped on the page.
    func open(path: String) -> Bool {
        guard let app = LeftoverFinder.identity(of: path) else { return false }
        open(app)
        return true
    }

    func choose(_ id: String, _ isChosen: Bool) {
        guard review?.files.first(where: { $0.id == id })?.isSystem == false else { return }
        if isChosen { review?.chosen.insert(id) } else { review?.chosen.remove(id) }
    }

    func closeReview() {
        work?.cancel()
        isWorking = false
        review = nil
    }

    /// Call only from a button that says what will happen.
    func removeChosen() async {
        guard let review, !isWorking, !review.chosen.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        // An app that still runs would write its files again.
        guard await around.quit(review.app.bundleID) else {
            outcome = .stillRunning(review.app.name)
            return
        }
        let files = review.files.filter { review.chosen.contains($0.id) }
        for agent in files where agent.isAgent {
            guard let data = FileManager.default.contents(atPath: agent.mark.path), let job = LaunchJob(data)
            else { continue }
            _ = await around.launchctl.run(["bootout", "\(Launchctl.userDomain)/\(job.label)"])
        }
        // It is gone because of us, so it needs no offer.
        apps.removeAll { $0.path == review.app.path && review.chosen.contains($0.path) }
        let failures = await removed.remove(
            files.map { ($0.mark, $0.size ?? 0) }, title: review.app.name)
        outcome =
            failures.isEmpty ? .removed(files.count, review.size) : .stayed(failures.map(\.mark.path))
        self.review = nil
        look()
    }

    func putBack(_ id: UUID) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        outcome = await removed.putBack(id) ? nil : .notAllBack
        look()
    }

    // MARK: The Mac

    /// Moved to another place, and not to the Trash.
    private static func isElsewhere(_ app: AppIdentity) -> Bool {
        NSWorkspace.shared.urlsForApplications(withBundleIdentifier: app.bundleID).contains {
            let path = $0.path(percentEncoded: false)
            return !path.contains("/.Trash") && FileManager.default.fileExists(atPath: path)
        }
    }

    /// Asks the app to quit, as the user would. Never forces it, because it may hold unsaved work.
    private static func quit(_ bundleID: String) async -> Bool {
        let running = { NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) }
        for app in running() { app.terminate() }
        for _ in 0..<50 where !running().isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
        return running().isEmpty
    }
}
