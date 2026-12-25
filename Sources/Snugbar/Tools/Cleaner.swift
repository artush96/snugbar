import AppKit
import Observation
import SnugbarCore

/// Finds what fills the disk, says what each thing is, and moves only what the user chose to the Trash.
@MainActor
@Observable
final class Cleaner: Tool {
    enum State: Equatable { case idle, scanning, finished, failed }

    enum Outcome: Equatable {
        case moved(Int64)
        case stayed(Int)
        case notAllBack
    }

    private static let checkEvery: TimeInterval = 3600

    private(set) var state = State.idle
    private(set) var found: [CleanFound] = []
    private(set) var chosen: Set<String> = []
    private(set) var free: Int64?
    private(set) var isWorking = false
    private(set) var outcome: Outcome?
    /// IDs of the apps that run now. Their caches are in use.
    private(set) var running: Set<String> = []
    let removed: RemovedFiles

    @ObservationIgnored private let settings: ConfigStore
    @ObservationIgnored private let scanner: any CleanScanning
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let home: String
    @ObservationIgnored private let readsFree: @Sendable () -> Int64?
    @ObservationIgnored private let openWindow: () -> Void
    @ObservationIgnored private let remind: ((Int64) -> Void)?
    @ObservationIgnored private let panel = OfferPanel()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var limit = CleanerSettings.never
    @ObservationIgnored private var hasReminded = false
    @ObservationIgnored private var turn = 0
    @ObservationIgnored var isSuspended = false

    /// - Parameters:
    ///   - openWindow: shows this tool's window.
    ///   - remind: takes the reminder. Tests use it.
    init(
        settings: ConfigStore, scanner: any CleanScanning = ScanProcess(),
        folder: URL = ConfigStore.defaultFile.deletingLastPathComponent().appending(path: "Cleaner"),
        home: String = Files.home, trash: @escaping RemovedFiles.Trash = RemovedFiles.moveToTrash,
        readsFree: @escaping @Sendable () -> Int64? = { Files.freeSpace }, remind: ((Int64) -> Void)? = nil,
        openWindow: @escaping () -> Void = {}
    ) {
        self.settings = settings
        self.scanner = scanner
        self.folder = folder
        self.home = home
        self.readsFree = readsFree
        self.remind = remind
        self.openWindow = openWindow
        removed = RemovedFiles(file: folder.appending(path: "removed.json"), home: home, trash: trash)
    }

    private var options: CleanerSettings { settings.settings.cleaner }
    var chosenSize: Int64 { found.filter { chosen.contains($0.id) }.reduce(0) { $0 + $1.size } }

    func run(_ action: ToolAction) throws(ActionFailure) {}

    func settingsChanged() {
        guard options.remindsBelow != limit else { return }
        limit = options.remindsBelow
        hasReminded = false
        timer?.invalidate()
        timer = nil
        guard limit != CleanerSettings.never else { return }
        let timer = Timer(timeInterval: Self.checkEvery, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkSpace() }
        }
        timer.tolerance = Self.checkEvery / 6
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        checkSpace()
    }

    func stop() {
        turn += 1
        scanner.stop()
        timer?.invalidate()
        timer = nil
        panel.close()
    }

    func forget() {
        removed.forget()
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Free space

    func checkSpace() {
        Task { [weak self, readsFree] in
            let free = await Task.detached(priority: .utility) { readsFree() }.value
            guard let self, let free, self.timer != nil || self.limit == CleanerSettings.never else { return }
            self.free = free
            let isLow = self.limit != CleanerSettings.never && free < Int64(self.limit) * 1_000_000_000
            // Once, and again only after there was enough room in between.
            if isLow, !self.hasReminded { self.tell(free) }
            self.hasReminded = isLow
        }
    }

    private func tell(_ free: Int64) {
        if let remind { return remind(free) }
        panel.show(
            Strings.diskLow, note: Strings.onlyFree(free), symbol: "internaldrive", button: Strings.look,
            openWindow)
    }

    // MARK: Looking

    func scan() async {
        guard state != .scanning, !isWorking else { return }
        turn += 1
        let current = turn
        state = .scanning
        found = []
        chosen = []
        outcome = nil
        running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        checkSpace()
        var cleanOptions = CleanOptions(options)
        cleanOptions.home = home
        let isComplete = await scanner.scan(cleanOptions) { [weak self] item in
            guard let self, self.turn == current else { return }
            // The first result is only to look at.
            if self.options.hasLooked, item.kind.level == .comesBack, !self.isInUse(item) {
                self.chosen.insert(item.id)
            }
            self.found.append(item)
        }
        guard turn == current else { return }
        state = isComplete ? .finished : .failed
        if isComplete, !options.hasLooked { settings.edit { $0.settings.cleaner.hasLooked = true } }
    }

    func stopScan() {
        guard state == .scanning else { return }
        turn += 1
        scanner.stop()
        state = found.isEmpty ? .idle : .finished
    }

    func isInUse(_ item: CleanFound) -> Bool { item.owner.map(running.contains) ?? false }

    func items(of kind: CleanKind) -> [CleanFound] {
        found.filter { $0.kind == kind }.sorted { $0.size > $1.size }
    }

    func choose(_ ids: [String], _ isChosen: Bool) {
        if isChosen { chosen.formUnion(ids) } else { chosen.subtract(ids) }
    }

    // MARK: Removing

    /// Call only from a button that says what will happen.
    func removeChosen() async {
        let items = found.filter { chosen.contains($0.id) }
        guard state != .scanning, !isWorking, !items.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        let failures = await removed.remove(
            items.map { ($0.mark, $0.size) }, title: Strings.cleanTitle(items.count),
            except: options.excluded)
        let stayed = Set(failures.map(\.mark.path))
        let moved = items.filter { !stayed.contains($0.id) }.reduce(0) { $0 + $1.size }
        found.removeAll { chosen.contains($0.id) && !stayed.contains($0.id) }
        chosen = []
        outcome = stayed.isEmpty ? .moved(moved) : .stayed(stayed.count)
        checkSpace()
    }

    func putBack(_ id: UUID) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        outcome = await removed.putBack(id) ? nil : .notAllBack
    }
}
