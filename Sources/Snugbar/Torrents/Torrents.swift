import AppKit
import Observation
import SnugbarCore
import UniformTypeIdentifiers

/// Loads files that many people share with each other. Tests replace it.
@MainActor
protocol TorrentRunning: AnyObject {
    var isRunning: Bool { get }
    var onReport: ((TorrentReport) -> Void)? { get set }
    var onCrash: (() -> Void)? { get set }
    func start() -> Bool
    func send(_ command: TorrentCommand)
    func stop()
}

extension TorrentProcess: TorrentRunning {}

/// The list of torrents. The work itself is done by another process, which runs only while there is something to do.
@MainActor
@Observable
final class Torrents: Tool {
    static let ending = "torrent"
    /// Seconds without work until the process ends.
    private static let patience: TimeInterval = 60
    private static let mostCrashes = 3

    private(set) var torrents: [TorrentState] = []
    private(set) var hasVPN = false
    /// Chosen by the user, but not started yet.
    private(set) var offered: [TorrentSource] = []
    private(set) var hasUnreadable = false
    private(set) var hasCrashed = false
    private(set) var notTrashed: String?
    /// The one that shows its files.
    private(set) var opened: InfoHash?
    let removed: RemovedFiles

    @ObservationIgnored let settings: ConfigStore
    @ObservationIgnored private let engine: any TorrentRunning
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let sleep: any SleepBlocking
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let tell: (String) -> Void
    @ObservationIgnored private let openWindow: () -> Void
    @ObservationIgnored private var sent: EngineSettings?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var idleSince: Date?
    @ObservationIgnored private var crashes: [Date] = []
    @ObservationIgnored private var isAwake = false
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored var isSuspended = false

    init(
        settings: ConfigStore,
        folder: URL = ConfigStore.defaultFile.deletingLastPathComponent().appending(path: "Torrents"),
        engine: (any TorrentRunning)? = nil, sleep: any SleepBlocking = SleepBlocker(),
        home: String = Files.home, trash: @escaping RemovedFiles.Trash = RemovedFiles.moveToTrash,
        now: @escaping () -> Date = { .now }, tell: @escaping (String) -> Void = { _ in },
        openWindow: @escaping () -> Void = {}
    ) {
        self.settings = settings
        self.folder = folder
        self.engine = engine ?? TorrentProcess(folder: folder)
        self.sleep = sleep
        self.now = now
        self.tell = tell
        self.openWindow = openWindow
        removed = RemovedFiles(file: folder.appending(path: "Removed/removed.json"), home: home, trash: trash)
        self.engine.onReport = { [weak self] in self?.received($0) }
        self.engine.onCrash = { [weak self] in self?.crashed() }
    }

    private var options: TorrentSettings { settings.settings.torrents }
    var target: String { options.folder ?? Files.home + "/Downloads" }
    var down: Int { torrents.reduce(0) { $0 + $1.down } }
    var up: Int { torrents.reduce(0) { $0 + $1.up } }
    var loading: [TorrentState] { torrents.filter { [.loading, .findingInfo].contains($0.status) } }

    func run(_ action: ToolAction) throws(ActionFailure) {}

    func settingsChanged() {
        if !isStarted {
            isStarted = true
            // Nothing in the list: no process.
            let files =
                (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)))
                ?? []
            if files.contains(where: { $0.count == 45 && $0.hasSuffix(".json") }) { _ = wake() }
        }
        sendSettings()
        stayAwake()
    }

    func stop() {
        engine.stop()
        timer?.invalidate()
        timer = nil
        if isAwake { sleep.release() }
        isAwake = false
        torrents = []
        sent = nil
    }

    /// The list goes, the files stay.
    func forget() {
        removed.forget()
        let folder = folder
        let settings = settings
        Task {
            // The process saves once more when it ends.
            try? await Task.sleep(for: .seconds(3))
            guard !settings.settings.torrents.isOn else { return }
            try? FileManager.default.removeItem(at: folder)
        }
    }

    // MARK: The process

    private func wake() -> Bool {
        if engine.isRunning { return true }
        guard engine.start() else {
            hasCrashed = true
            return false
        }
        hasCrashed = false
        idleSince = nil
        sent = nil
        sendSettings()
        engine.send(.look(opened))
        let timer = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer?.invalidate()
        self.timer = timer
        return true
    }

    /// Slow times begin and end, and the process ends when nothing is going on.
    func tick() {
        sendSettings()
        guard engine.isRunning,
            !torrents.contains(where: { $0.isActive || $0.status == .waiting || $0.status == .noVPN })
        else {
            idleSince = nil
            return
        }
        let since = idleSince ?? now()
        idleSince = since
        guard now().timeIntervalSince(since) >= Self.patience, opened == nil else { return }
        engine.stop()
        timer?.invalidate()
        timer = nil
    }

    private func sendSettings() {
        guard engine.isRunning else { return }
        let next = options.engine(now: now())
        guard next != sent else { return }
        sent = next
        engine.send(.settings(next))
    }

    private func crashed() {
        crashes = crashes.filter { now().timeIntervalSince($0) < 300 } + [now()]
        guard crashes.count < Self.mostCrashes else {
            hasCrashed = true
            torrents = []
            return stayAwake()
        }
        _ = wake()
    }

    func tryAgain() {
        crashes = []
        _ = wake()
    }

    private func received(_ report: TorrentReport) {
        let before = Dictionary(torrents.map { ($0.hash, $0) }) { first, _ in first }
        if report.torrents != torrents { torrents = report.torrents }
        if report.hasVPN != hasVPN { hasVPN = report.hasVPN }
        for torrent in torrents where torrent.size > 0 && torrent.done >= torrent.size {
            guard let old = before[torrent.hash], old.status == .loading, options.tellsWhenDone else {
                continue
            }
            tell(Strings.torrentFinished(torrent.name))
        }
        stayAwake()
    }

    private func stayAwake() {
        let isNeeded = options.staysAwake && !loading.isEmpty
        guard isNeeded != isAwake else { return }
        if isNeeded {
            isAwake = sleep.hold(keepsScreenOn: false, until: nil)
        } else {
            sleep.release()
            isAwake = false
        }
    }

    // MARK: Adding

    static func isTorrent(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "magnet" || url.isFileURL && url.pathExtension.lowercased() == ending
    }

    /// From a click on a link, from the Finder, or dropped on the window.
    func open(_ urls: [URL]) {
        offer(
            urls.filter(Self.isTorrent).map { url in
                guard url.isFileURL else { return TorrentSource(magnet: url.absoluteString) }
                return (try? Data(contentsOf: url)).flatMap { TorrentSource(file: Array($0)) }
            })
        openWindow()
    }

    /// - Returns: false when it isn't a magnet link.
    func open(text: String) -> Bool {
        let source = TorrentSource(magnet: text)
        offer([source])
        return source != nil
    }

    private func offer(_ sources: [TorrentSource?]) {
        hasUnreadable = sources.contains(nil)
        for source in sources.compactMap(\.self) {
            if torrents.contains(where: { $0.hash == source.hash }) {
                show(source.hash)
            } else if !offered.contains(where: { $0.hash == source.hash }) {
                offered.append(source)
            }
        }
    }

    func dropOffer() { if !offered.isEmpty { offered.removeFirst() } }

    /// - Parameter skipped: files that aren't wanted.
    func add(_ source: TorrentSource, to folder: String, skipped: Set<Int>, isInOrder: Bool) {
        offered.removeAll { $0.hash == source.hash }
        guard wake() else { return }
        let count = source.info.flatMap(TorrentInfo.init)?.files.count ?? 0
        let priorities = (0..<count).map { skipped.contains($0) ? FilePriority.skip : .normal }
        engine.send(
            .add(
                source, folder: folder, priorities: count == 0 ? nil : priorities, isInOrder: isInOrder,
                isPaused: false))
    }

    // MARK: One of them

    func send(_ command: TorrentCommand) { if wake() { engine.send(command) } }

    func show(_ hash: InfoHash?) {
        opened = opened == hash ? nil : hash
        if engine.isRunning || opened != nil { send(.look(opened)) }
    }
    func windowClosed() { if opened != nil { show(nil) } }

    func toggle(_ torrent: TorrentState) {
        let rests = [.paused, .done, .failed].contains(torrent.status)
        send(rests ? .start(torrent.hash) : .pause(torrent.hash))
    }

    func reveal(_ torrent: TorrentState) {
        let folder = URL(filePath: torrent.folder)
        let file = torrent.root.map { folder.appending(path: $0) }
        if let file, FileMark(file.path(percentEncoded: false)) != nil {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } else {
            NSWorkspace.shared.open(folder)
        }
    }

    /// - Parameter withFiles: the user said yes to exactly that.
    func remove(_ torrent: TorrentState, withFiles: Bool) async {
        notTrashed = nil
        if opened == torrent.hash { show(nil) }
        send(.remove(torrent.hash))
        torrents.removeAll { $0.hash == torrent.hash }
        guard withFiles, let root = torrent.root, !root.isEmpty, !root.contains("/"), !root.hasPrefix(".")
        else { return }
        // The process lets go of the files first.
        try? await Task.sleep(for: .milliseconds(500))
        let path = Files.realPath(torrent.folder).map { $0 + "/" + root } ?? torrent.folder + "/" + root
        guard let mark = FileMark(path) else { return }
        let failures = await removed.remove([(mark, Int64(torrent.done))], title: torrent.name)
        if !failures.isEmpty { notTrashed = torrent.name }
    }

    // MARK: Links and files of this kind

    /// macOS asks the user itself before it changes who opens a link.
    static func becomeOwner() {
        let app = Bundle.main.bundleURL
        Task {
            try? await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "magnet")
            if let type = UTType(filenameExtension: ending) {
                try? await NSWorkspace.shared.setDefaultApplication(at: app, toOpen: type)
            }
        }
    }
}
