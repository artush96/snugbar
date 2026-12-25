import AppKit
import Observation
import SnugbarCore

/// Removes an app together with its files, and offers the files of apps that were deleted in another way.
@MainActor
@Observable
final class Uninstaller: Tool {
    enum List: CaseIterable { case installed, gone }

    /// The files of several deleted apps.
    struct Batch: Equatable {
        let apps: [OrphanApp]
        /// Only those with the ID of one of the apps. Matches by name need a look at the single app.
        let files: [LeftoverFile]
        var size: Int64 { files.reduce(0) { $0 + ($1.size ?? 0) } }
        var hasUnsure: Bool { apps.contains { !$0.orphan.isLikely } }
        var needsFullAccess: Bool { files.contains { $0.size == nil } }
    }

    struct Review: Equatable {
        let app: AppIdentity
        /// Deleted long ago, and found by what it left.
        var isOld: Bool { app.path.isEmpty }
        var files: [LeftoverFile]
        var chosen: Set<String>
        /// The app itself is among the files.
        var isInstalled: Bool { files.contains { $0.reason == nil } }
        /// Some of the chosen files are in a folder that macOS keeps closed.
        var needsFullAccess: Bool { files.contains { $0.size == nil && chosen.contains($0.id) } }
        var size: Int64 { files.filter { chosen.contains($0.id) }.reduce(0) { $0 + ($1.size ?? 0) } }
    }

    enum Outcome: Equatable {
        case removed(Int, Int64)
        case stillRunning(String)
        /// Some stayed. The paths of those that macOS or our rules protect.
        case stayed([String])
        /// These need Finder, and the user doesn't let Snugbar use it.
        case needsFinder([String])
        case needsFullAccess([String])
        case notAllBack
    }

    /// What the tool needs from the Mac. Tests replace it.
    struct Surroundings {
        var folders = LeftoverFinder.appFolders
        var home = Files.home
        var root = ""
        /// Updates delete an app and add the new one within seconds.
        var patience = Duration.seconds(20)
        /// In the Trash it was the user, unless the new version of an update follows at once.
        var trashPatience = Duration.seconds(1)
        var isTrash: @Sendable (String) -> Bool = Files.isInTrash
        var hasFullAccess: @Sendable () -> Bool = { Files.hasFullAccess }
        var isElsewhere: @MainActor (AppIdentity) -> Bool = Uninstaller.isElsewhere
        var isKnown: @Sendable (String) -> Bool = OrphanFinder.isKnown
        var quit: @MainActor (String) async -> Bool = Uninstaller.quit
        var launchctl = Launchctl.live
        var trash: RemovedFiles.Trash = RemovedFiles.moveToTrash
        var finder: RemovedFiles.Finder = FinderTrash.move
        var folder = ConfigStore.defaultFile.deletingLastPathComponent().appending(path: "Uninstaller")
        /// Tests take the offer here.
        var offer: (@MainActor (AppIdentity, Int, Int64) -> Void)?
    }

    private(set) var apps: [AppIdentity] = []
    private(set) var review: Review?
    /// Which list the window shows.
    var list = List.installed
    /// Nil until someone looked.
    private(set) var orphans: [OrphanApp]?
    private(set) var isLookingForOrphans = false
    /// IDs of the deleted apps whose files should go together.
    private(set) var chosenOrphans: Set<String> = []
    /// What would go. The window asks as long as this is here.
    private(set) var batch: Batch?
    private(set) var isWorking = false
    private(set) var outcome: Outcome?
    let removed: RemovedFiles

    @ObservationIgnored private let settings: ConfigStore
    @ObservationIgnored private let around: Surroundings
    @ObservationIgnored private let openWindow: () -> Void
    @ObservationIgnored private let closeWindow: () -> Void
    @ObservationIgnored private let watcher = FolderWatcher()
    @ObservationIgnored private let panel = OfferPanel()
    @ObservationIgnored private let message = MessagePanel()
    /// Finds the known apps again when they were moved, such as to the Trash.
    @ObservationIgnored private var places: [String: FilePlace] = [:]
    /// The app whose files the window or the question is about.
    @ObservationIgnored private var offered: String?
    /// Apps that disappeared a moment ago, until it is clear whether they come back.
    @ObservationIgnored private var missing: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var waiting: [String: AppIdentity] = [:]
    @ObservationIgnored private var saved: [AppIdentity] = []
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var looking: Task<Void, Never>?
    @ObservationIgnored private var orphanLook: Task<Void, Never>?
    /// IDs that are in use, although no app in the list has them.
    @ObservationIgnored private var inUse: Set<String> = []
    @ObservationIgnored private var isWatching = false
    @ObservationIgnored private var isStopping = false
    @ObservationIgnored var isSuspended = false

    private static let latency = 0.3
    private static let afterDrop: Duration = .milliseconds(400)
    private var indexFile: URL { around.folder.appending(path: "apps.json") }

    /// - Parameter openWindow: shows this tool's window.
    init(
        settings: ConfigStore, around: Surroundings = Surroundings(), openWindow: @escaping () -> Void = {},
        closeWindow: @escaping () -> Void = {}
    ) {
        self.settings = settings
        self.around = around
        self.openWindow = openWindow
        self.closeWindow = closeWindow
        removed = RemovedFiles(
            file: around.folder.appending(path: "removed.json"), home: around.home, root: around.root,
            trash: around.trash, finder: around.finder, hasFullAccess: around.hasFullAccess)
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
            watcher.start(around.folders.map { URL(filePath: $0) }, latency: Self.latency) { [weak self] in
                self?.noticeMissing()
                self?.look()
            }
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
        isStopping = true
        watcher.stop()
        for task in missing.values { task.cancel() }
        missing = [:]
        work?.cancel()
        looking?.cancel()
        orphanLook?.cancel()
        panel.close()
        message.close()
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
        for app in apps where !present.contains(app.bundleID) { wait(for: app) }
        if found != apps { apps = found }
        for app in found { places[app.path] = FilePlace(app.path) }
        saveIndex()
    }

    /// Reading every app takes a second. This is only a look at whether the known ones are still there.
    private func noticeMissing() {
        for app in apps where !FileManager.default.fileExists(atPath: app.path) { wait(for: app) }
    }

    /// Soon asks about the files of an app that disappeared, unless it comes back.
    private func wait(for app: AppIdentity) {
        guard isWatching, missing[app.bundleID] == nil else { return }
        let isTrashed = places[app.path]?.path.map(around.isTrash) == true
        waiting[app.bundleID] = app
        missing[app.bundleID] = Task { [weak self, around] in
            try? await Task.sleep(for: isTrashed ? around.trashPatience : around.patience)
            guard !Task.isCancelled else { return }
            await self?.offer(app)
        }
    }

    /// Our own Dock says so at once, also for an app that wasn't in one of the watched folders.
    func wasTrashed(_ app: AppIdentity) {
        guard isWatching else { return }
        missing.removeValue(forKey: app.bundleID)?.cancel()
        apps.removeAll { $0.path == app.path }
        waiting[app.bundleID] = app
        missing[app.bundleID] = Task { [weak self] in
            // Until the icon in the Dock has swallowed it.
            try? await Task.sleep(for: Self.afterDrop)
            guard !Task.isCancelled else { return }
            await self?.offer(app)
        }
    }

    private func settle(_ id: String) {
        waiting[id] = nil
        missing.removeValue(forKey: id)?.cancel()
        // Put back from the Trash, so its files are needed again.
        if offered == id, !isWorking {
            panel.close()
            closeWindow()
            offered = nil
        }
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
        var staysWaiting = false
        defer {
            if !staysWaiting { waiting[app.bundleID] = nil }
            missing[app.bundleID] = nil
            saveIndex()
        }
        guard !around.isElsewhere(app), !options.excludedApps.contains(where: { $0.bundleID == app.bundleID })
        else { return }
        let files = await find(app).filter { $0.certainty != .shared }
        guard !Task.isCancelled, !files.isEmpty else { return }
        let size = files.reduce(0) { $0 + ($1.size ?? 0) }
        let review = Self.review(of: app, files)
        // Full Disk Access starts to work after a restart of Snugbar. Then it asks again.
        staysWaiting = review.needsFullAccess
        if let offer = around.offer { return offer(app, files.count, size) }
        offered = app.bundleID
        // Not over something the user is choosing right now.
        guard self.review == nil, !isWorking else {
            panel.show(
                Strings.appWasRemoved(app.name), note: Strings.filesStayed(files.count, size),
                symbol: "shippingbox", button: Strings.look
            ) { [weak self] in
                self?.open(app)
                self?.openWindow()
            }
            return
        }
        outcome = nil
        self.review = review
        openWindow()
    }

    // MARK: Deleted long ago

    /// Only when the user opens that list. Nothing is looked for in the background.
    func lookForOrphans() {
        orphanLook?.cancel()
        isLookingForOrphans = true
        let excluded = Set(options.excludedApps.map { $0.bundleID.lowercased() })
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        orphanLook = Task { [weak self, around] in
            let result = await Task.detached(priority: .userInitiated) {
                // Read again: an app that was installed a moment ago must not look gone.
                let apps = LeftoverFinder.apps(in: around.folders)
                return OrphanFinder.find(
                    apps: apps, running: running, home: around.home, root: around.root,
                    isKnown: around.isKnown)
            }.value
            guard !Task.isCancelled, let self else { return }
            // The app in question may only be updating.
            let waiting = Set(waiting.keys.map { $0.lowercased() })
            inUse = result.installed
            orphans = result.apps.filter {
                let id = $0.id.lowercased()
                return !excluded.contains(id) && !waiting.contains(id)
            }
            chosenOrphans.formIntersection(orphans?.map(\.id) ?? [])
            isLookingForOrphans = false
        }
    }

    func choose(orphans ids: [String], _ isChosen: Bool) {
        if isChosen { chosenOrphans.formUnion(ids) } else { chosenOrphans.subtract(ids) }
    }

    /// Finds the files of the chosen apps and lets the window ask. Removes nothing.
    func prepareBatch() async {
        let chosen = (orphans ?? []).filter { chosenOrphans.contains($0.id) }
        guard !chosen.isEmpty, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        outcome = nil
        var files: [LeftoverFile] = []
        for app in chosen {
            for file in await find(app.identity, others: identitiesInUse)
            where file.certainty == .sure && !files.contains(where: { $0.id == file.id }) {
                files.append(file)
            }
        }
        // The window may be closed by now, and then nobody is there to answer.
        guard !isStopping, chosenOrphans == Set(chosen.map(\.id)) else { return }
        batch = Batch(apps: chosen, files: files)
    }

    func cancelBatch() { batch = nil }

    /// Call only from a button that says what will happen.
    func remove(_ batch: Batch) async {
        self.batch = nil
        guard !isWorking, !batch.files.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        for app in batch.apps {
            guard await around.quit(app.id) else {
                outcome = .stillRunning(app.name)
                return
            }
        }
        outcome = await move(
            batch.files,
            title: batch.apps.count == 1 ? batch.apps[0].name : Strings.deletedApps(batch.apps.count))
        chosenOrphans = []
        lookForOrphans()
    }

    private var identitiesInUse: [AppIdentity] {
        inUse.map { AppIdentity(bundleID: $0, name: "", path: "") }
    }

    func open(_ orphan: OrphanApp) {
        open(orphan.identity, choosesSure: orphan.orphan.isLikely, others: identitiesInUse)
    }

    private static func review(of app: AppIdentity, _ files: [LeftoverFile]) -> Review {
        Review(
            app: app, files: files,
            chosen: Set(files.filter { $0.certainty == .sure }.map(\.id)))
    }

    private func find(_ app: AppIdentity, others more: [AppIdentity] = []) async -> [LeftoverFile] {
        let others = apps.filter { $0.path != app.path } + more
        return await Task.detached(priority: .userInitiated) { [around] in
            LeftoverFinder.files(
                of: app, others: others, home: around.home, root: around.root,
                canLookInside: around.hasFullAccess())
        }.value
    }

    // MARK: Review

    /// Shows what belongs to the app. Removes nothing.
    /// - Parameter choosesSure: false leaves every choice to the user.
    func open(_ app: AppIdentity, choosesSure: Bool = true, others: [AppIdentity] = []) {
        work?.cancel()
        outcome = nil
        review = nil
        isWorking = true
        work = Task { [weak self] in
            guard let files = await self?.find(app, others: others), !Task.isCancelled, let self else {
                return
            }
            self.isWorking = false
            self.review = Self.review(of: app, files)
            if !choosesSure { self.review?.chosen = [] }
        }
    }

    /// For an app that the user dropped on the page.
    func open(path: String) -> Bool {
        guard let app = LeftoverFinder.identity(of: path) else { return false }
        open(app)
        return true
    }

    func choose(_ id: String, _ isChosen: Bool) {
        guard review?.files.contains(where: { $0.id == id }) == true else { return }
        if isChosen { review?.chosen.insert(id) } else { review?.chosen.remove(id) }
    }

    /// Goes back to the list of apps, or closes the window when it was only a question.
    func keepFiles() {
        if offered != nil, offered == review?.app.bundleID { closeWindow() } else { closeReview() }
    }

    func windowClosed() {
        guard !isStopping else { return }
        if let offered { waiting[offered] = nil }
        offered = nil
        saveIndex()
        // What is being moved now goes on.
        guard review == nil || !isWorking else { return }
        outcome = nil
        batch = nil
        chosenOrphans = []
        closeReview()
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
        // It is gone because of us, so it needs no offer.
        apps.removeAll { $0.path == review.app.path && review.chosen.contains($0.path) }
        let result = await move(files, title: review.app.name)
        outcome = result
        let isDone = if case .removed = result { true } else { false }
        self.review = nil
        if review.isOld { lookForOrphans() }
        // The question is answered. A window that the user opened stays.
        if offered == review.app.bundleID, isDone {
            closeWindow()
            message.show(Strings.text(of: result), symbol: "trash", seconds: 3)
        }
        look()
    }

    /// In one go, so macOS asks for the password only once.
    private func move(_ files: [LeftoverFile], title: String) async -> Outcome {
        for agent in files where agent.isAgent {
            guard let data = FileManager.default.contents(atPath: agent.mark.path), let job = LaunchJob(data)
            else { continue }
            _ = await around.launchctl.run(["bootout", "\(Launchctl.userDomain)/\(job.label)"])
        }
        let failures = await removed.remove(files.map { ($0.mark, $0.size ?? 0) }, title: title)
        let stayed = failures.map(\.mark.path)
        if failures.isEmpty { return .removed(files.count, files.reduce(0) { $0 + ($1.size ?? 0) }) }
        if failures.contains(where: { $0.failure == .needsFullAccess }) { return .needsFullAccess(stayed) }
        if failures.contains(where: { $0.failure == .finderNotAllowed }) { return .needsFinder(stayed) }
        return .stayed(stayed)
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
