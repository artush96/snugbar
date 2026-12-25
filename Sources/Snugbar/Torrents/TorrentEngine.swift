import Foundation
import Network
import SnugbarCore

/// Loads and shares all torrents. It runs in a process of its own: what it reads comes from strangers.
@MainActor
final class TorrentEngine {
    private static let mostCalls = 25
    private static let mostStrangers = 20
    private static let savesEvery: TimeInterval = 10

    /// Another one each time, so nobody can follow the user.
    let id: [UInt8] = Array("-SB0100-".utf8) + (0..<12).map { _ in .random(in: 33...126) }
    let key = Int.random(in: 0...0x7FFF_FFFF)
    let way = NetWay()
    let nodes = NodeNet()
    private(set) var settings = EngineSettings()
    private(set) var port = 0
    private(set) var tasks: [TorrentTask] = []
    var usesNodes: Bool { settings.usesDHT && nodes.isOpen }
    var time: Double { ProcessInfo.processInfo.systemUptime }
    /// Everything chosen of one torrent is here.
    var onFinished: ((InfoHash) -> Void)?

    private let folder: URL
    private let isLocal: Bool
    private var listener: NWListener?
    private var strangers: [ObjectIdentifier: PeerLink] = [:]
    private var timer: Timer?
    private var quarters = 0
    private var down = SpeedLimit()
    private var up = SpeedLimit()
    private var open: InfoHash?
    private var isChanged = false
    private var lastSave = Date.distantPast
    private var lastTry = Date.distantPast
    private var wasOpen = false

    /// - Parameters:
    ///   - folder: where the list is kept.
    ///   - isLocal: tests stay on this Mac.
    init(folder: URL, isLocal: Bool = false) {
        self.folder = folder
        self.isLocal = isLocal
    }

    func start() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let saved = folder.appending(path: "port")
        port = (try? String(contentsOf: saved, encoding: .utf8)).flatMap(Int.init) ?? 0
        // Always the same one, for those who opened it in their router.
        if !(49_152...65_535).contains(port) {
            port = Int.random(in: 49_152...65_535)
            try? Files.writePrivately(Data(String(port).utf8), to: saved)
        }
        if !isLocal { way.start() }
        let files =
            (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let records = files.filter { $0.pathExtension == "json" && $0.lastPathComponent != "nodes.json" }
            .compactMap { try? JSONDecoder().decode(TorrentRecord.self, from: Data(contentsOf: $0)) }
        tasks = records.sorted { $0.added < $1.added }.map { TorrentTask($0, engine: self) }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.quarter() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        save()
        for task in tasks { task.rest() }
        closeDoor()
        way.stop()
    }

    // MARK: The door

    /// Where others can call us.
    private func openDoor(_ now: Date) {
        guard now.timeIntervalSince(lastTry) > 10 else { return }
        lastTry = now
        let way = way.tcp()
        way.allowLocalEndpointReuse = true
        if isLocal { way.requiredInterfaceType = .loopback }
        guard let number = UInt16(exactly: port).flatMap(NWEndpoint.Port.init),
            let listener = try? NWListener(using: way, on: number)
        else { return }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.called(by: connection) }
        }
        listener.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { if case .failed = state { self?.listener = nil } }
        }
        listener.start(queue: .main)
        self.listener = listener
    }

    private func closeDoor() {
        listener?.cancel()
        listener = nil
        for link in Array(strangers.values) { link.end() }
        strangers = [:]
        if nodes.isOpen { saveNodes() }
        nodes.close()
    }

    private func called(by connection: NWConnection) {
        guard strangers.count < Self.mostStrangers else { return connection.cancel() }
        var address: PeerAddress?
        if case .hostPort(let host, let port) = connection.endpoint {
            // Without the part that names the network.
            let name = "\(host)".split(separator: "%").first.map(String.init) ?? ""
            address = PeerAddress(host: name, port: Int(port.rawValue))
        }
        let link = PeerLink(connection, address: address, isIncoming: true)
        strangers[ObjectIdentifier(link)] = link
        link.onEnd = { [weak self, weak link] in
            if let link { self?.strangers[ObjectIdentifier(link)] = nil }
        }
        link.onHello = { [weak self, weak link] hello in
            guard let self, let link else { return }
            strangers[ObjectIdentifier(link)] = nil
            guard let task = tasks.first(where: { $0.hash == hello.hash }) else { return link.end() }
            task.welcome(link, hello)
        }
        link.start(nil)
    }

    var mayCall: Bool {
        way.isOpen
            && tasks.reduce(0) { $0 + $1.links.values.count { $0.hello == nil } } < Self.mostCalls
    }

    func call(_ address: PeerAddress) -> PeerLink? {
        guard way.isOpen, let port = UInt16(exactly: address.port).flatMap(NWEndpoint.Port.init) else {
            return nil
        }
        let connection = NWConnection(host: NWEndpoint.Host(address.host), port: port, using: way.tcp())
        return PeerLink(connection, address: address, isIncoming: false)
    }

    func mayLoad(_ bytes: Int) -> Bool { down.take(bytes, now: time) }
    func didNotLoad(_ bytes: Int) { down.giveBack(bytes) }
    func maySend(_ bytes: Int) -> Bool { up.take(bytes, now: time) }

    // MARK: Time

    private func quarter() {
        quarters += 1
        for task in tasks.shuffled() { task.quarter() }
        guard quarters % 4 == 0 else { return }
        let now = Date.now
        let isOther = !isLocal && way.look()
        if !way.isOpen || isOther {
            // At once and without a goodbye: that would go another way.
            for task in tasks { task.rest(saysGoodbye: false) }
            closeDoor()
            lastTry = .distantPast
        }
        guard way.isOpen else { return }
        plan()
        let isNeeded = tasks.contains(where: \.isRunning)
        if isNeeded, listener == nil { openDoor(now) }
        if isNeeded, settings.usesDHT, !nodes.isOpen, !isLocal {
            let known = (try? Data(contentsOf: folder.appending(path: "nodes.json")))
                .flatMap { try? JSONDecoder().decode([Node].self, from: $0) }
            nodes.open(port, interface: settings.onlyVPN ? way.vpn?.index : nil, known: known ?? [])
        }
        if !isNeeded, listener != nil { closeDoor() }
        if !settings.usesDHT, nodes.isOpen { nodes.close() }
        nodes.tick(now)
        for task in tasks { task.tick(now) }
        for link in Array(strangers.values) where now.timeIntervalSince(link.since) > 20 { link.end() }
        if isChanged, now.timeIntervalSince(lastSave) > Self.savesEvery { save() }
    }

    /// Who may load now. Those that are done share beside them.
    private func plan() {
        var free = settings.atOnce
        for task in tasks {
            let mayRun =
                !task.record.isPaused && !task.record.isOver && task.failure == nil && !task.isChecking
            if mayRun, task.isDone {
                task.start()
            } else if mayRun, free > 0 {
                free -= 1
                task.start()
            } else {
                task.rest()
            }
        }
    }

    // MARK: What the user wants

    func run(_ command: TorrentCommand) {
        switch command {
        case .settings(let next):
            let isOther = next.onlyVPN != settings.onlyVPN
            settings = next
            down.rate = next.down
            up.rate = next.up
            guard isOther else { return }
            for task in tasks { task.rest(saysGoodbye: false) }
            closeDoor()
            lastTry = .distantPast
            way.onlyVPN = next.onlyVPN
            _ = way.look()
        case .add(let source, let folder, let priorities, let isInOrder, let isPaused):
            guard !tasks.contains(where: { $0.hash == source.hash }) else { return }
            let record = TorrentRecord(
                source: source, folder: folder, priorities: priorities, isInOrder: isInOrder,
                isPaused: isPaused)
            tasks.append(TorrentTask(record, engine: self))
            save()
        case .start(let hash): task(hash)?.setPaused(false)
        case .pause(let hash): task(hash)?.setPaused(true)
        case .remove(let hash):
            guard let task = task(hash) else { return }
            task.setPaused(true)
            tasks.removeAll { $0 === task }
            try? FileManager.default.removeItem(at: file(of: hash))
        case .choose(let hash, let files, let priority): task(hash)?.choose(files, priority)
        case .inOrder(let hash, let isInOrder): task(hash)?.setInOrder(isInOrder)
        case .check(let hash): task(hash)?.check()
        case .ask(let hash): task(hash)?.askAgain()
        case .look(let hash): open = hash
        }
    }

    func task(_ hash: InfoHash) -> TorrentTask? { tasks.first { $0.hash == hash } }

    func finished(_ task: TorrentTask) {
        save()
        onFinished?(task.hash)
    }

    var report: TorrentReport {
        var report = TorrentReport()
        report.torrents = tasks.map { $0.state(withDetails: $0.hash == open) }
        report.hasVPN = !NetWay.tunnels().isEmpty
        return report
    }

    // MARK: Keeping

    func changed() { isChanged = true }

    private func file(of hash: InfoHash) -> URL { folder.appending(path: hash.hex + ".json") }

    private func save() {
        isChanged = false
        lastSave = .now
        for task in tasks {
            guard let data = try? JSONEncoder().encode(task.saved) else { continue }
            try? Files.writePrivately(data, to: file(of: task.hash))
        }
    }

    private func saveNodes() {
        guard let data = try? JSONEncoder().encode(Array(nodes.known.prefix(50))) else { return }
        try? Files.writePrivately(data, to: folder.appending(path: "nodes.json"))
    }
}
