import AppKit
import SnugbarCore

@testable import Snugbar

final class FakeMicrophones: MicrophoneControlling {
    var all: [Microphone] = [Microphone(id: "built-in", isDefault: true, isMuted: false, volume: nil)]
    var onChange: (@MainActor () -> Void)?
    var volumes: [String: Float?] = [:]

    func set(_ id: String, isMuted: Bool, volume: Float?) {
        volumes[id] = volume
        all = all.map {
            guard $0.id == id, $0.isMuted != nil else { return $0 }
            return Microphone(
                id: id, isDefault: $0.isDefault, isMuted: isMuted,
                volume: $0.volume == nil ? nil : isMuted ? 0 : volume ?? 0.5)
        }
    }
    func listen(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stop() { onChange = nil }
}

final class FakeUsers: DeviceUserFinding {
    var users: Set<DeviceUser> = []
    var onChange: (@MainActor () -> Void)?
    func users(of device: WatchedDevice) -> Set<DeviceUser> { users.filter { $0.device == device } }
    func listen(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stop() { onChange = nil }
}

final class FakeCamera: MirrorCamera {
    var access = CameraAccess.allowed
    var answer = CameraAccess.allowed
    var works = true
    var isOn = false
    var isMirrored = false
    var starts = 0
    let layer: CALayer = {
        let layer = CAGradientLayer()
        layer.colors = [NSColor.systemTeal.cgColor, NSColor.systemIndigo.cgColor]
        return layer
    }()
    var onChange: (() -> Void)?
    func ask() async { access = answer }
    func start(_ id: String?, isMirrored: Bool) async -> Bool {
        starts += 1
        isOn = works
        self.isMirrored = isMirrored
        return works
    }
    func stop() { isOn = false }
}

final class FakeMice: MouseFinding {
    var isConnected = true
    var onChange: (@MainActor () -> Void)?
    func listen(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stop() { onChange = nil }
}

final class FakeTap: MouseTapping {
    var isAllowed = true
    var decide: (@MainActor (MouseEvent) -> MouseDecision)?
    func start(_ decide: @escaping @MainActor (MouseEvent) -> MouseDecision) -> Bool {
        self.decide = isAllowed ? decide : nil
        return isAllowed
    }
    func stop() { decide = nil }
}

func temporaryDefaults() -> UserDefaults {
    MemoryDefaults()
}

/// Keeps values in memory. A suite with a name of its own leaves a file in the user's Preferences folder for every test.
private final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]

    init() { super.init(suiteName: nil)! }

    override func object(forKey name: String) -> Any? { values[name] }
    override func string(forKey name: String) -> String? { values[name] as? String }
    override func dictionary(forKey name: String) -> [String: Any]? { values[name] as? [String: Any] }
    override func set(_ value: Any?, forKey name: String) { values[name] = value }
    override func set(_ value: Bool, forKey name: String) { values[name] = value }
    override func removeObject(forKey name: String) { values[name] = nil }
}

extension ToolHost {
    /// Tools that touch no microphone, camera, mouse or file of the user.
    static func standIns(settings: ConfigStore) -> ToolHost {
        ToolHost(
            settings: settings,
            make: { id, settings in
                switch id {
                case .keepAwake: return KeepAwake(settings: settings)
                case .micMute:
                    return MicMute(
                        settings: settings, microphones: FakeMicrophones(), defaults: temporaryDefaults(),
                        say: { _ in })
                case .watch:
                    let finder = FakeUsers()
                    finder.users = [
                        DeviceUser(device: .mic, app: "us.zoom.xos", name: "Zoom", isCertain: true),
                        DeviceUser(device: .camera, app: "us.zoom.xos", name: "Zoom", isCertain: false),
                    ]
                    return DeviceWatch(
                        settings: settings, finder: finder,
                        file: FileManager.default.temporaryDirectory.appending(
                            path: "snugbar-watch-\(UUID())/uses.json"), isAway: { false }, say: { _ in })
                case .mirror: return Mirror(settings: settings, camera: FakeCamera(), showsWindow: false)
                case .mouse: return Mouse(settings: settings, devices: FakeMice(), tap: FakeTap())
                case .keys:
                    return ShowKeys(
                        settings: settings, tap: FakeKeyTap(), readsSecret: { false }, showsWindow: false)
                case .uninstaller:
                    return Uninstaller(settings: settings, around: TemporaryMac().uninstaller())
                case .cleaner:
                    let mac = TemporaryMac()
                    return Cleaner(
                        settings: settings, scanner: FakeScanner(), folder: mac.data, home: mac.home,
                        trash: mac.trash, readsFree: { 48_000_000_000 }, remind: { _ in })
                case .stats:
                    return Stats(
                        settings: settings, reader: FakeStats(), power: FakePower(),
                        readsFree: { 48_000_000_000 }, showsItem: false, say: { _ in })
                case .background:
                    return BackgroundItems(settings: settings, around: TemporaryMac().background())
                case .archives:
                    let mac = TemporaryMac()
                    return Archives(
                        settings: settings, program: .test(), owners: FakeOwners(), folder: mac.data,
                        home: mac.home, trash: mac.trash, reveal: { _ in })
                case .rules:
                    let mac = TemporaryMac()
                    return FolderRules(
                        settings: settings, home: mac.home, folder: mac.data, trash: mac.trash,
                        program: .test(), tell: { _, _ in }, runShortcut: { _, _ in false }, ask: { _ in })
                case .dock:
                    let mac = TemporaryMac()
                    return Dock(
                        settings: settings, tools: nil, apple: FakeAppleDock(), power: FakePower(),
                        windows: FakeWindows(),
                        programs: { [] }, showsWindow: false, removed: mac.removedByHand, home: mac.home,
                        note: DockNote(file: mac.data.appending(path: "Dock/note.txt")),
                        meetings: { FakeMeetings() }, readsTrash: { false },
                        ring: {})
                case .torrents:
                    let mac = TemporaryMac()
                    return Torrents(
                        settings: settings, folder: mac.data, engine: FakeTorrents(), sleep: FakeSleep(),
                        home: mac.home, trash: mac.trash)
                case .notch:
                    return Notch(
                        settings: settings, tools: nil, meetings: FakeMeetings(), power: FakePower(),
                        folder: TemporaryMac().data, showsWindow: false, ring: {})
                }
            })
    }
}

final class FakeKeyTap: KeyTapping {
    var isAllowed = true
    var seesClicks = false
    var onKey: (@MainActor (KeyFacts) -> Void)?
    var onClick: (@MainActor () -> Void)?
    func start(
        seesClicks: Bool, onKey: @escaping @MainActor (KeyFacts) -> Void,
        onClick: @escaping @MainActor () -> Void
    ) -> Bool {
        self.seesClicks = seesClicks
        self.onKey = isAllowed ? onKey : nil
        self.onClick = isAllowed ? onClick : nil
        return isAllowed
    }
    func stop() {
        onKey = nil
        onClick = nil
    }
}

final class FakeScanner: CleanScanning {
    var items: [CleanFound] = []
    var isComplete = true
    var isStopped = false
    func scan(_ options: CleanOptions, found: @escaping @MainActor (CleanFound) -> Void) async -> Bool {
        for item in items { found(item) }
        return isComplete
    }
    func stop() { isStopped = true }
}

final class FakeTorrents: TorrentRunning {
    var isRunning = false
    var refuses = false
    var sent: [TorrentCommand] = []
    var onReport: ((TorrentReport) -> Void)?
    var onCrash: (() -> Void)?
    func start() -> Bool {
        isRunning = !refuses
        return isRunning
    }
    func send(_ command: TorrentCommand) { sent.append(command) }
    func stop() { isRunning = false }
}

final class FakePower: PowerReading {
    var battery: Battery? = Battery(percent: 64, isPluggedIn: true)
    var onChange: (@MainActor () -> Void)?
    func listen(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stop() { onChange = nil }
}

final class FakeStats: StatsReading {
    private(set) var count = 0
    func sample() -> StatsSample {
        count += 1
        let time = Double(count)
        return StatsSample(
            date: Date(timeIntervalSince1970: 1_800_000_000 + time * 2),
            ticks: ProcessorTicks(
                busy: [UInt32(count * 100 + Int(60 * sin(time / 4)))], idle: UInt32(count * 200)),
            memory: 0.6 + 0.05 * sin(time / 9),
            network: NetworkBytes([
                "en0": .init(received: UInt64(count * 2_400_000), sent: UInt64(count * 90_000))
            ]))
    }
    func busiest() async -> [BusyApp] {
        [BusyApp(id: 1, name: "Xcode", load: 1.4), BusyApp(id: 2, name: "Safari", load: 0.2)]
    }
}

/// A home, an app folder and a Trash of our own, so tests never touch the user's.
struct TemporaryMac: Sendable {
    let base: String
    var home: String { base + "/home" }
    var root: String { base + "/root" }
    var trashFolder: String { base + "/trash" }
    /// Apps must be in the home folder: the rules allow nothing else outside of /Applications.
    var apps: String { home + "/Applications" }
    var data: URL { URL(filePath: base + "/data") }

    init() {
        let path = FileManager.default.temporaryDirectory.appending(path: "snugbar-mac-\(UUID())")
            .path(percentEncoded: false)
        try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        base = Files.realPath(path) ?? path
        for folder in [home, root, trashFolder, apps] {
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        }
    }

    var trash: RemovedFiles.Trash {
        { [trashFolder] url in
            let target = URL(filePath: "\(trashFolder)/\(UUID())-\(url.lastPathComponent)")
            try FileManager.default.moveItem(at: url, to: target)
            return target
        }
    }

    @MainActor var removedByHand: RemovedFiles {
        RemovedFiles(file: data.appending(path: "Dock/removed.json"), home: home, trash: trash, byHand: true)
    }

    func write(_ path: String, _ data: Data = Data("text".utf8)) throws {
        let folder = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try data.write(to: URL(filePath: path))
    }

    func addApp(_ name: String, _ id: String) throws {
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": id, "CFBundleName": name], format: .xml, options: 0)
        try write("\(apps)/\(name).app/Contents/Info.plist", info)
    }

    func exists(_ path: String) -> Bool { FileMark(path) != nil }

    /// Stands in for Finder: moves what it gets to the Trash of this folder.
    var finder: RemovedFiles.Finder {
        { [root] paths in
            let bin = root + "/.Trash/" + UUID().uuidString
            try? FileManager.default.createDirectory(atPath: bin, withIntermediateDirectories: true)
            for path in paths {
                try? FileManager.default.moveItem(
                    atPath: path, toPath: bin + "/" + (path as NSString).lastPathComponent)
            }
            return .asked
        }
    }

    func uninstaller() -> Uninstaller.Surroundings {
        var around = Uninstaller.Surroundings()
        around.folders = [apps]
        around.home = home
        around.root = root
        around.patience = .milliseconds(150)
        around.hasFullAccess = { true }
        around.isElsewhere = { _ in false }
        around.isKnown = { _ in false }
        around.quit = { _ in true }
        around.launchctl = Launchctl { _ in nil }
        around.trash = trash
        around.finder = finder
        around.folder = data
        around.offer = { _, _, _ in }
        return around
    }

    func background() -> BackgroundItems.Surroundings {
        var around = BackgroundItems.Surroundings()
        around.home = home
        around.root = root
        around.launchctl = Launchctl { _ in nil }
        around.trash = trash
        around.folder = data
        around.tell = { _ in }
        return around
    }
}

/// The tests that count what is left in the whole process would count each other's work, so they take turns.
@MainActor
enum CountingTurn {
    private static var isTaken = false

    static func take() async {
        while isTaken { try? await Task.sleep(for: .milliseconds(20)) }
        isTaken = true
    }

    static func give() { isTaken = false }
}

/// A tool that does nothing.
@MainActor
final class FakeTool: Tool {
    var isSuspended = false
    func settingsChanged() {}
    func stop() {}
    func run(_ action: ToolAction) throws(ActionFailure) {}
}

/// Holds nothing, so the Mac sleeps as usual during the tests.
@MainActor
final class FakeSleep: SleepBlocking {
    func hold(keepsScreenOn: Bool, until end: Date?) -> Bool { true }
    func release() {}
}

/// Never the Dock of the user.
final class FakeAppleDock: AppleDocking {
    var kept: [DockItem] = [
        DockItem(.app, path: "/System/Applications/Calendar.app", bundleID: "com.apple.iCal"),
        DockItem(.app, path: "/System/Applications/Notes.app", bundleID: "com.apple.Notes"),
        DockItem(.folder, path: "/Users/Shared"),
    ]
    var isHidden = false
    var refuses = false
    func items() -> [DockItem] { kept }
    func badges() async -> [String: String] { [:] }
    private(set) var side: DockSide?
    func hide(from side: DockSide) -> Bool {
        isHidden = !refuses
        self.side = side
        return !refuses
    }
    private(set) var isHandedOver = false
    func giveBack() { isHidden = false }
    func handOver() { isHandedOver = true }
}

final class FakeWindows: WindowReading {
    var canRead = true
    var canTakePictures = true
    var all: [AppWindow] = []
    var picture = NSImage(size: NSSize(width: 200, height: 120), flipped: false) { area in
        NSColor.systemTeal.setFill()
        area.fill()
        return true
    }
    private(set) var isFollowed = false
    private(set) var pictured: [UInt32] = []
    private var onChange: (@MainActor (String) -> Void)?

    func windows(of app: String) async -> [AppWindow] { all.filter { $0.app == app } }
    func pictures(of windows: [AppWindow], each: @escaping @MainActor (UInt32, NSImage) -> Void) async {
        for window in windows where canTakePictures && !window.isMinimized {
            pictured.append(window.id)
            each(window.id, picture)
        }
    }
    func minimize(_ id: UInt32, _ isMinimized: Bool) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].isMinimized = isMinimized
        onChange?(all[index].app)
    }
    func bringUp(_ window: AppWindow) async { minimize(window.id, false) }
    func close(_ window: AppWindow) async { all.removeAll { $0.id == window.id } }
    func follow(_ onChange: @escaping @MainActor (String) -> Void) {
        self.onChange = onChange
        isFollowed = true
    }
    func stop() {
        onChange = nil
        isFollowed = false
    }
}

/// Remembers who opens what, instead of asking macOS.
final class FakeOwners: FileOwning {
    var all: [String: String] = [:]
    var refuses = false
    func owner(of type: String) -> String? { all[type] }
    func setOwner(_ app: String, of type: String) async -> Bool {
        if !refuses { all[type] = app }
        return !refuses
    }
}

final class FakeMeetings: MeetingReading {
    var access = MeetingAccess.notAsked
    private(set) var asks = 0
    private(set) var reads = 0
    func ask() async {
        asks += 1
        access = .allowed
    }
    func next(at now: Date) -> Meeting? {
        reads += 1
        guard access == .allowed else { return nil }
        return Meeting(
            title: "Weekly plan", start: now.addingTimeInterval(600), end: now.addingTimeInterval(4200),
            link: URL(string: "https://meet.google.com/abc"))
    }
}

final class FakeCopies: CopyPasting {
    static let all: [Clip] = [
        (ClipType.text, "Thanks for the photos! Thursday works for me."),
        (.link, "https://example.com/spring/garden"), (.color, "#4F7CAC"), (.email, "name@example.com"),
    ].enumerated().map { index, copy in
        Clip(
            id: index + 1, kind: .text, type: copy.0, title: copy.1, name: "", isPinned: false, recency: 0,
            size: 0, source: nil, hasWords: false, excerpt: "", origin: .unknown, madeAt: .now,
            isTimeExact: true)
    }
    private(set) var used: [Int] = []
    private(set) var opened = 0
    var offeredCopies: [Clip]?
    func recentCopies() async -> [Clip]? { Self.all }
    func pasteCopy(_ number: Int) async throws(ActionFailure) {}
    func openHistory() { opened += 1 }
    func use(_ clip: Clip) async { used.append(Int(clip.id)) }
}

extension ArchiveProgram {
    /// The app built together with the tests.
    static var ownProgram: URL {
        Bundle(for: FakeScanner.self).bundleURL.deletingLastPathComponent().appending(path: "Snugbar")
    }
    static func test() -> ArchiveProgram { ArchiveProgram(program: ownProgram) }
}
