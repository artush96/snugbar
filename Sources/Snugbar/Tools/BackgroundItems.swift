import AppKit
import Observation
import SnugbarCore

/// Something that starts by itself, with a name that people know.
struct BackgroundItem: Identifiable, Equatable, Sendable {
    let path: String
    let place: LaunchJob.Place
    let job: LaunchJob?
    let status: JobStatus
    let name: String
    /// For the icon.
    let bundleID: String?
    /// It appeared since the tool was turned on and wasn't looked at yet.
    var isNew = false
    var id: String { path }

    var isApple: Bool { (path as NSString).lastPathComponent.hasPrefix("com.apple.") }
    /// The others belong to macOS' side of the disk and need the password.
    var canSwitch: Bool { place != .system && job != nil && status != .programMissing }
    /// Only a leftover: its program is gone or it was never a job.
    var canRemove: Bool { place == .user && (status == .programMissing || status == .damaged) }
}

/// Lists what macOS starts by itself, and turns single items off and on.
@MainActor
@Observable
final class BackgroundItems: Tool {
    enum Problem: Equatable {
        case notSwitched(String)
        case notRemoved(String)
        case notAllBack
    }

    /// What the tool needs from the Mac. Tests replace it.
    struct Surroundings {
        var home = Files.home
        var root = ""
        var launchctl = Launchctl.live
        var trash: RemovedFiles.Trash = RemovedFiles.moveToTrash
        var folder = ConfigStore.defaultFile.deletingLastPathComponent().appending(path: "Background")
        /// Tests take the message here.
        var tell: (@MainActor ([String]) -> Void)?

        func folder(_ place: LaunchJob.Place) -> String {
            place == .user ? home + "/" + place.folder : root + place.folder
        }
    }

    private(set) var items: [BackgroundItem] = []
    private(set) var isLoading = false
    private(set) var isWorking = false
    private(set) var problem: Problem?
    let removed: RemovedFiles

    @ObservationIgnored private let settings: ConfigStore
    @ObservationIgnored private let around: Surroundings
    @ObservationIgnored private let openWindow: () -> Void
    @ObservationIgnored private let watcher = FolderWatcher()
    @ObservationIgnored private let panel = OfferPanel()
    @ObservationIgnored private var isWatching = false
    /// Nil before the first look, when everything would be new.
    @ObservationIgnored private var known: Set<String>?
    @ObservationIgnored private var fresh: Set<String> = []
    @ObservationIgnored private var turn = 0
    @ObservationIgnored var isSuspended = false

    private var knownFile: URL { around.folder.appending(path: "known.json") }

    /// - Parameter openWindow: shows this tool's window.
    init(settings: ConfigStore, around: Surroundings = Surroundings(), openWindow: @escaping () -> Void = {})
    {
        self.settings = settings
        self.around = around
        self.openWindow = openWindow
        removed = RemovedFiles(
            file: around.folder.appending(path: "removed.json"), home: around.home, trash: around.trash)
        if let data = try? Data(contentsOf: knownFile) {
            known = try? JSONDecoder().decode(Set<String>.self, from: data)
        }
    }

    private var options: BackgroundSettings { settings.settings.background }

    func run(_ action: ToolAction) throws(ActionFailure) {}

    func settingsChanged() {
        guard options.tellsNew != isWatching else { return }
        isWatching = options.tellsNew
        if isWatching {
            watcher.start(LaunchJob.Place.allCases.map { URL(filePath: around.folder($0)) }) { [weak self] in
                self?.lookForNew()
                // Only while the page was opened. Otherwise nobody sees the list.
                if self?.items.isEmpty == false { Task { await self?.refresh() } }
            }
            lookForNew()
        } else {
            watcher.stop()
        }
    }

    func stop() {
        turn += 1
        watcher.stop()
        panel.close()
    }

    func forget() {
        removed.forget()
        try? FileManager.default.removeItem(at: around.folder)
    }

    // MARK: New ones

    private func lookForNew() {
        Task { [weak self, around] in
            let paths = await Task.detached(priority: .utility) { Self.paths(around) }.value
            self?.compare(Set(paths.map(\.path)))
        }
    }

    private func compare(_ paths: Set<String>) {
        guard isWatching, paths != known else { return }
        let new = known.map { paths.subtracting($0) } ?? []
        known = paths
        do {
            try Files.writePrivately(JSONEncoder().encode(paths), to: knownFile)
        } catch {
            Log.config.error(
                "The list of background items was not saved: \(error.localizedDescription, privacy: .private)"
            )
        }
        let shown = new.filter { !($0 as NSString).lastPathComponent.hasPrefix("com.apple.") }
        guard !shown.isEmpty else { return }
        fresh.formUnion(shown)
        Task { [weak self, around] in
            let names = await Task.detached {
                shown.sorted().map { Self.name(path: $0, job: Self.job(at: $0)).name }
            }.value
            guard let self, self.isWatching else { return }
            if let tell = around.tell { return tell(names) }
            self.panel.show(
                Strings.newBackground(names), note: Strings.newBackgroundNote, symbol: "bolt.badge.clock",
                button: Strings.look, self.openWindow)
        }
    }

    // MARK: The list

    /// Asks macOS about every item. Only the page calls this.
    func refresh() async {
        turn += 1
        let current = turn
        isLoading = items.isEmpty
        let found = await Self.read(around)
        guard turn == current else { return }
        items = found.map {
            var item = $0
            item.isNew = fresh.contains(item.path)
            return item
        }
        isLoading = false
    }

    /// The user has seen the new ones.
    func leavePage() { fresh = [] }

    var shown: [BackgroundItem] { items.filter { options.showsApple || !$0.isApple } }

    func setOn(_ item: BackgroundItem, _ isOn: Bool) async {
        guard !isWorking, item.canSwitch, let job = item.job else { return }
        isWorking = true
        defer { isWorking = false }
        problem = nil
        let name = "\(Launchctl.userDomain)/\(job.label)"
        if isOn {
            _ = await around.launchctl.run(["enable", name])
            _ = await around.launchctl.run(["bootstrap", Launchctl.userDomain, item.path])
        } else {
            _ = await around.launchctl.run(["disable", name])
            _ = await around.launchctl.run(["bootout", name])
        }
        // Believe what macOS says now, not what we asked for.
        for attempt in 0..<5 {
            if attempt > 0 { try? await Task.sleep(for: .milliseconds(300)) }
            await refresh()
            guard let now = items.first(where: { $0.id == item.id }) else { return }
            if (now.status != .off) == isOn { return }
        }
        problem = .notSwitched(item.name)
    }

    /// Only for leftovers, and only to the Trash.
    func remove(_ item: BackgroundItem) async {
        guard !isWorking, item.canRemove, let mark = FileMark(item.path) else { return }
        isWorking = true
        defer { isWorking = false }
        problem = nil
        if let job = item.job {
            _ = await around.launchctl.run(["bootout", "\(Launchctl.userDomain)/\(job.label)"])
        }
        let failures = await removed.remove([(mark, 0)], title: item.name)
        if !failures.isEmpty { problem = .notRemoved(item.name) }
        await refresh()
    }

    func putBack(_ id: UUID) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        problem = await removed.putBack(id) ? nil : .notAllBack
        await refresh()
    }

    // MARK: Reading, in the background

    private nonisolated static func paths(_ around: Surroundings) -> [(place: LaunchJob.Place, path: String)]
    {
        LaunchJob.Place.allCases.flatMap { place in
            let folder = around.folder(place)
            return Files.names(in: folder).filter { $0.hasSuffix(".plist") && !$0.hasPrefix(".") }
                .map { (place, folder + "/" + $0) }
        }
    }

    private nonisolated static func job(at path: String) -> LaunchJob? {
        guard let file = try? FileHandle(forReadingFrom: URL(filePath: path)),
            let data = try? file.read(upToCount: LaunchJob.largestFile + 1)
        else { return nil }
        return LaunchJob(data)
    }

    private nonisolated static func read(_ around: Surroundings) async -> [BackgroundItem] {
        let launchctl = around.launchctl
        async let userOff = launchctl.run(["print-disabled", Launchctl.userDomain])
        async let systemOff = launchctl.run(["print-disabled", "system"])
        let off = (
            user: LaunchState.turnedOff(await userOff ?? ""),
            system: LaunchState.turnedOff(await systemOff ?? "")
        )
        var items: [BackgroundItem] = []
        for (place, path) in paths(around) {
            let job = job(at: path)
            var state: LaunchState?
            if let job {
                let domain = place == .system ? "system" : Launchctl.userDomain
                state = await launchctl.run(["print", "\(domain)/\(job.label)"]).map(LaunchState.init)
            }
            let names = place == .system ? off.system : off.user
            let (name, bundleID) = name(path: path, job: job)
            items.append(
                BackgroundItem(
                    path: path, place: place, job: job,
                    status: JobStatus(
                        job: job, state: state, isOff: job.map { names.contains($0.label) } ?? false,
                        isProgramMissing: isMissing(job?.program)), name: name, bundleID: bundleID))
        }
        return items.sorted {
            if $0.status.isBroken != $1.status.isBroken { return $0.status.isBroken }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// Only when macOS says for certain that there is nothing.
    private nonisolated static func isMissing(_ program: String?) -> Bool {
        guard let program, program.hasPrefix("/") else { return false }
        var info = stat()
        return stat(program, &info) != 0 && errno == ENOENT
    }

    private nonisolated static func name(path: String, job: LaunchJob?) -> (name: String, bundleID: String?) {
        let label = job?.label ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        for id in job?.apps ?? [] {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
                let app = InstalledApp(url: url)
            {
                return (app.name, app.bundleID)
            }
        }
        if let program = job?.program, let end = program.range(of: ".app/"),
            let app = InstalledApp(url: URL(filePath: String(program[..<end.lowerBound]) + ".app"))
        {
            return (app.name, app.bundleID)
        }
        if label.hasPrefix("homebrew.mxcl.") { return (Strings.homebrew(String(label.dropFirst(14))), nil) }
        // "com.maker.product.helper" without the first word.
        let parts = label.split(separator: ".")
        return (parts.count > 2 ? parts.dropFirst().joined(separator: " ") : label, nil)
    }
}
