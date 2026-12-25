import Foundation
import SnugbarCore

/// What is kept of a torrent between two starts.
struct TorrentRecord: Codable, Equatable {
    var source: TorrentSource
    var folder: String
    /// Nil until its files are known.
    var root: String?
    var have: Data?
    var priorities: [FilePriority]?
    var isInOrder = false
    var isPaused = false
    /// Shared enough. Different from a pause: it is done.
    var isOver = false
    var uploaded = 0
    var downloaded = 0
    var added = Date.now
}

/// Loads and shares one torrent.
@MainActor
final class TorrentTask {
    private enum Extension { static let peers = 1, info = 2 }
    private static let mostLinks = 45
    private static let mostCandidates = 1500
    private static let largestInfo = 16 << 20
    private static let infoPart = 16_384
    private static let patience: TimeInterval = 40
    private static let openUploads = 4

    private unowned let engine: TorrentEngine
    private(set) var record: TorrentRecord
    private(set) var info: TorrentInfo?
    private(set) var picker: PiecePicker?
    private var disk: TorrentDisk?
    private(set) var links: [ObjectIdentifier: PeerLink] = [:]
    private var candidates: [PeerAddress] = []
    /// When we may try again, and how often it failed.
    private var tried: [PeerAddress: (next: Date, count: Int)] = [:]
    private var banned: Set<String> = []
    /// Who sent parts of a piece, to know whom to blame.
    private var senders: [Int: Set<String>] = [:]
    private var writing: Set<Int> = []
    private var serving = 0
    private(set) var isRunning = false
    private(set) var isChecking = false
    private var checkedPieces = 0
    private var checkNumber = 0
    private(set) var failure: TorrentFailure?
    private var infoParts: [Int: [UInt8]] = [:]
    private var infoSize: Int?
    private var infoAsked: [Int: Date] = [:]
    private var trackers: [TrackerLine] = []
    private var lastChoke = Date.distantPast
    private var lastExchange = Date.distantPast
    private var lastSearch = Date.distantPast
    private var turn = 0
    private var down = SpeedMeter()
    private var up = SpeedMeter()
    private var hasSaidCompleted = false

    private final class TrackerLine {
        var urls: [String]
        var call: TrackerCall?
        var next = Date.distantPast
        var failures = 0
        var isWorking: Bool?
        var note: String?
        init(_ urls: [String]) { self.urls = urls }
    }

    var hash: InfoHash { record.source.hash }
    /// Everything chosen is here.
    var isDone: Bool { picker?.isDone == true }

    init(_ record: TorrentRecord, engine: TorrentEngine) {
        self.record = record
        self.engine = engine
        trackers = record.source.trackers.map(TrackerLine.init)
        if let raw = record.source.info, let info = TorrentInfo(raw), info.hash == record.source.hash {
            learned(info)
        }
    }

    private func learned(_ info: TorrentInfo) {
        self.info = info
        record.source.info = info.raw
        record.source.name = info.name
        let have = record.have.flatMap { PieceSet(info.pieces, Array($0)) } ?? PieceSet(info.pieces)
        var picker = PiecePicker(
            info, have: have, priorities: record.priorities, salt: Int.random(in: 0...0xFFFF))
        picker.isInOrder = record.isInOrder
        self.picker = picker
        let root = record.root ?? TorrentDisk.freeRoot(info, in: record.folder)
        record.root = root
        disk = TorrentDisk(info, folder: record.folder, root: root)
        engine.changed()
    }

    // MARK: Starting and stopping

    func start() {
        guard !isRunning, !isChecking else { return }
        isRunning = true
        failure = nil
        record.isPaused = false
        for line in trackers { line.next = .distantPast }
        lastSearch = .distantPast
        tried = [:]
        guard let disk, let picker, let info else { return }
        let needed = info.files.indices.filter { picker.done(of: info.files[$0]) > 0 }
        Task {
            await disk.makeEmptyFiles()
            if await !disk.hasFiles(needed) { fail(.filesMissing) }
        }
    }

    /// Rests without the user having said so, for example while others load.
    func rest(saysGoodbye: Bool = true) {
        guard isRunning else { return }
        isRunning = false
        if saysGoodbye { announce(.stopped) }
        for link in Array(links.values) { link.end() }
        links = [:]
        for line in trackers where saysGoodbye == false { line.call?.cancel() }
        writing = []
        senders = [:]
        // Half a piece isn't kept.
        if let have = picker?.have { picker?.setHave(have) }
        disk?.close()
        engine.changed()
    }

    func setPaused(_ isPaused: Bool) {
        record.isPaused = isPaused
        if isPaused {
            stopCheck()
            rest()
        } else {
            failure = nil
            // The user wants to share it longer.
            if record.isOver { record.isOver = false }
            sharesFurther = isDone
        }
        engine.changed()
    }
    /// Started again after it was shared enough.
    private var sharesFurther = false

    private func fail(_ reason: TorrentFailure) {
        failure = reason
        rest()
    }

    func check() {
        guard let disk, let info, !isChecking else { return }
        rest()
        failure = nil
        isChecking = true
        checkedPieces = 0
        checkNumber += 1
        let number = checkNumber
        Task {
            var have = PieceSet(info.pieces)
            for piece in 0..<info.pieces {
                if await disk.isRight(piece) { have.insert(piece) }
                guard isChecking, number == checkNumber else { return }
                checkedPieces = piece + 1
            }
            picker?.setHave(have)
            isChecking = false
            engine.changed()
        }
    }
    private func stopCheck() { isChecking = false }

    // MARK: Choices

    func choose(_ files: [Int], _ priority: FilePriority) {
        picker?.set(priority, for: files)
        record.priorities = picker?.priorities
        if priority != .skip, !isDone { record.isOver = false }
        for link in links.values { updateWish(link) }
        engine.changed()
    }

    func setInOrder(_ isInOrder: Bool) {
        record.isInOrder = isInOrder
        picker?.isInOrder = isInOrder
        engine.changed()
    }

    func askAgain() {
        for line in trackers where line.call == nil { line.next = .distantPast }
        lastSearch = .distantPast
        tried = [:]
    }

    var saved: TorrentRecord {
        var record = record
        record.have = picker.map { Data($0.have.bytes) }
        return record
    }

    // MARK: Others

    func add(_ addresses: [PeerAddress]) {
        for address in addresses
        where candidates.count < Self.mostCandidates && !banned.contains(address.host)
            && !candidates.contains(address)
        {
            candidates.append(address)
        }
    }

    private func call(_ now: Date) {
        guard !(isDone && links.count >= Self.mostLinks / 2) else { return }
        let connected = Set(links.values.flatMap { [$0.address, $0.listens] }.compactMap(\.self))
        for address in candidates where links.count < Self.mostLinks && engine.mayCall {
            guard !connected.contains(address), !banned.contains(address.host),
                tried[address].map({ $0.next <= now }) ?? true
            else { continue }
            let count = (tried[address]?.count ?? 0) + 1
            // Longer and longer pauses.
            tried[address] = (now + min(60 * pow(2, Double(count)), 3600), count)
            guard let link = engine.call(address) else { continue }
            attach(link)
            link.start(PeerHello(hash: hash, id: engine.id, hasDHT: engine.usesNodes))
        }
        if candidates.count > Self.mostCandidates * 2 / 3 {
            candidates.removeAll { (tried[$0]?.count ?? 0) > 3 }
        }
    }

    private func attach(_ link: PeerLink) {
        links[ObjectIdentifier(link)] = link
        link.onHello = { [weak self, weak link] hello in
            guard let self, let link else { return }
            greeted(link, hello)
        }
        link.onMessage = { [weak self, weak link] message in
            guard let self, let link else { return }
            received(message, from: link)
        }
        link.onEnd = { [weak self, weak link] in
            guard let self, let link else { return }
            links[ObjectIdentifier(link)] = nil
            if let pieces = link.pieces { picker?.seen(pieces, isGone: true) }
            picker?.giveBack(link.requests.keys)
        }
    }

    /// Someone who called us and named this torrent.
    func welcome(_ link: PeerLink, _ hello: PeerHello) {
        guard isRunning, links.count < Self.mostLinks + 10,
            link.address.map({ !banned.contains($0.host) }) ?? true
        else { return link.end() }
        attach(link)
        link.send(PeerHello(hash: hash, id: engine.id, hasDHT: engine.usesNodes).encoded)
        greeted(link, hello)
    }

    private func greeted(_ link: PeerLink, _ hello: PeerHello) {
        // Another torrent, or we called ourselves.
        guard hello.hash == hash, hello.id != engine.id else { return link.end() }
        // Twice the same one.
        if links.values.contains(where: { $0 !== link && $0.hello?.id == hello.id }) { return link.end() }
        if let address = link.address, !link.isIncoming { tried[address] = (.now + 60, 0) }
        if hello.hasExtensions { link.send(.extended(0, extensionHello)) }
        if let have = picker?.have, have.count > 0 { link.send(.bitfield(have.bytes)) }
    }

    private var extensionHello: [UInt8] {
        var names: [String: Bencode] = ["ut_metadata": .int(Extension.info)]
        if info?.isPrivate != true { names["ut_pex"] = .int(Extension.peers) }
        var hello: [String: Bencode] = [
            "m": .dict(names), "v": .text("Snugbar"), "reqq": .int(200), "p": .int(engine.port),
        ]
        if let info { hello["metadata_size"] = .int(info.raw.count) }
        return Bencode.dict(hello).encoded
    }

    private func received(_ message: PeerMessage, from link: PeerLink) {
        switch message {
        case .keepAlive, .unknown, .port: break
        case .choke:
            link.theyChoke = true
            picker?.giveBack(link.requests.keys)
            link.requests = [:]
        case .unchoke:
            link.theyChoke = false
            link.lastData = .now
            ask(link)
        case .interested:
            link.theyWant = true
            // A free place is given at once, not only at the next turn.
            if link.weChoke, links.values.count(where: { !$0.weChoke }) < Self.openUploads {
                link.weChoke = false
                link.send(.unchoke)
            }
        case .notInterested: link.theyWant = false
        case .have(let piece):
            guard let info else {
                if link.earlyHaves.count < 100_000 { link.earlyHaves.append(piece) }
                return
            }
            guard piece < info.pieces else { return link.end() }
            if link.pieces == nil { link.pieces = PieceSet(info.pieces) }
            guard link.pieces?.has(piece) == false else { return }
            link.pieces?.insert(piece)
            picker?.seen(piece)
            if !link.weWant, picker?.isWanted(piece) == true { updateWish(link) }
        case .bitfield(let bits):
            guard let info else {
                link.earlyPieces = bits
                return
            }
            // It comes once, as the first message.
            guard link.pieces == nil, let pieces = PieceSet(info.pieces, bits) else { return link.end() }
            link.pieces = pieces
            picker?.seen(pieces)
            updateWish(link)
        case .request(let block):
            guard !link.weChoke, let picker, picker.have.has(block.piece), block.offset >= 0,
                (1...131_072).contains(block.length), link.uploads.count < 250,
                block.offset + block.length <= picker.info.length(of: block.piece)
            else { return }
            link.uploads.append(block)
        case .cancel(let block): link.uploads.removeAll { $0 == block }
        case .piece(let piece, let offset, let data): got(piece, offset, data, from: link)
        case .extended(let id, let data): extended(id, data, from: link)
        }
    }

    private func updateWish(_ link: PeerLink) {
        guard let picker, let pieces = link.pieces else { return }
        let wants = picker.isInteresting(pieces)
        guard wants != link.weWant else { return }
        link.weWant = wants
        link.send(wants ? .interested : .notInterested)
        if wants { ask(link) }
    }

    // MARK: Loading

    private func ask(_ link: PeerLink) {
        guard isRunning, link.weWant, !link.theyChoke, let pieces = link.pieces, picker != nil,
            // A slow disk must not fill the memory.
            writing.count < 16
        else { return }
        // About two seconds of work, so the line never runs dry.
        let speed = link.down.speed(now: engine.time)
        let target = min(max(speed * 2 / TorrentInfo.block, 8), 200)
        guard link.requests.count <= target * 3 / 4 else { return }
        var count = 0
        while link.requests.count + count < target, engine.mayLoad(TorrentInfo.block) { count += 1 }
        guard count > 0 else { return }
        let blocks = picker?.pick(from: pieces, count: count, except: Set(link.requests.keys)) ?? []
        engine.didNotLoad((count - blocks.count) * TorrentInfo.block)
        for block in blocks {
            link.requests[block] = .now
            link.send(.request(block))
        }
    }

    private func got(_ piece: Int, _ offset: Int, _ data: [UInt8], from link: PeerLink) {
        let block = BlockID(piece: piece, offset: offset, length: data.count)
        guard link.requests.removeValue(forKey: block) != nil else { return }
        link.lastData = .now
        link.down.add(data.count, now: engine.time)
        down.add(data.count, now: engine.time)
        record.downloaded += data.count
        if let host = link.address?.host { senders[piece, default: []].insert(host) }
        if let whole = picker?.received(piece, offset: offset, data) { finish(piece, whole) }
        // Others may have been asked for the same one close to the end.
        for other in links.values where other !== link && other.requests[block] != nil {
            other.requests[block] = nil
            other.send(.cancel(block))
        }
        ask(link)
    }

    private func finish(_ piece: Int, _ data: [UInt8]) {
        guard let info, let disk, !writing.contains(piece) else { return }
        writing.insert(piece)
        Task {
            let isRight = await Task.detached { info.isRight(data, piece: piece) }.value
            let failure = isRight ? await disk.write(data, piece: piece) : nil
            guard isRunning, writing.remove(piece) != nil else { return }
            let from = senders.removeValue(forKey: piece) ?? []
            if let failure { return fail(failure) }
            picker?.finished(piece, isRight: isRight)
            guard isRight else {
                // Only one had a part in it, so it's clear who sent something wrong.
                if from.count == 1, let host = from.first { ban(host) }
                return
            }
            for link in links.values {
                link.send(.have(piece))
                if link.weWant { updateWish(link) }
            }
            if isDone { completed() }
            engine.changed()
        }
    }

    private func ban(_ host: String) {
        banned.insert(host)
        candidates.removeAll { $0.host == host }
        for link in links.values where link.address?.host == host { link.end() }
    }

    private func completed() {
        // Two who have everything have nothing to give to each other.
        for link in links.values where link.isSeed { link.end() }
        guard !hasSaidCompleted else { return }
        hasSaidCompleted = true
        if picker?.have.isFull == true { announce(.completed) }
        engine.finished(self)
    }

    // MARK: Sharing

    private func serve(_ link: PeerLink) {
        guard let info, let disk else { return }
        while let block = link.uploads.first, link.hasRoom, serving < 64, engine.maySend(block.length) {
            link.uploads.removeFirst()
            serving += 1
            Task {
                let data = await disk.read(
                    offset: block.piece * info.pieceLength + block.offset, count: block.length)
                serving -= 1
                guard isRunning, !link.isEnded else { return }
                guard let data else { return fail(.filesMissing) }
                link.send(.piece(block.piece, offset: block.offset, data: data))
                link.up.add(data.count, now: engine.time)
                up.add(data.count, now: engine.time)
                record.uploaded += data.count
            }
        }
    }

    /// Those who give the most get the most. One place is for somebody new, who had no chance yet.
    private func choose(_ now: Date) {
        guard now.timeIntervalSince(lastChoke) >= 10 else { return }
        lastChoke = now
        turn += 1
        let wanting = links.values.filter { $0.theyWant && $0.hello != nil }
        let time = engine.time
        let best = wanting.sorted {
            isDone
                ? $0.up.speed(now: time) > $1.up.speed(now: time)
                : $0.down.speed(now: time) > $1.down.speed(now: time)
        }
        var open = Set(best.prefix(Self.openUploads - 1).map(ObjectIdentifier.init))
        let kept = wanting.first { !$0.weChoke && !open.contains(ObjectIdentifier($0)) }
        if turn % 3 != 0, let kept {
            open.insert(ObjectIdentifier(kept))
        } else if let lucky = wanting.filter({ !open.contains(ObjectIdentifier($0)) }).randomElement() {
            open.insert(ObjectIdentifier(lucky))
        }
        for (id, link) in links where link.weChoke == open.contains(id) {
            link.weChoke.toggle()
            if link.weChoke { link.uploads = [] }
            link.send(link.weChoke ? .choke : .unchoke)
        }
    }

    // MARK: Extensions

    private func extended(_ id: Int, _ data: [UInt8], from link: PeerLink) {
        switch id {
        case 0:
            guard let hello = Bencode.parse(data) else { return }
            for (name, id) in hello["m"]?.dict ?? [:] {
                if let id = id.int, (0...255).contains(id) { link.extensions[name] = id == 0 ? nil : id }
            }
            link.infoSize = hello["metadata_size"]?.int
            if link.isIncoming, let host = link.address?.host, let port = hello["p"]?.int {
                link.listens = PeerAddress(host: host, port: port)
            }
        case Extension.peers:
            guard info?.isPrivate != true, let list = Bencode.parse(data) else { return }
            add(Array(PeerAddress.list(list["added"]?.bytes ?? []).prefix(100)))
        case Extension.info: infoMessage(data, from: link)
        default: break
        }
    }

    private func infoMessage(_ data: [UInt8], from link: PeerLink) {
        guard let (head, end) = Bencode.read(data), let kind = head["msg_type"]?.int,
            let part = head["piece"]?.int, part >= 0, part <= Self.largestInfo / Self.infoPart
        else { return }
        switch kind {
        case 0:
            guard let id = link.extensions["ut_metadata"] else { return }
            guard let raw = info?.raw, part * Self.infoPart < raw.count, link.hasRoom else {
                let no = Bencode.dict(["msg_type": .int(2), "piece": .int(part)])
                return link.send(.extended(id, no.encoded))
            }
            let start = part * Self.infoPart
            let answer = Bencode.dict([
                "msg_type": .int(1), "piece": .int(part), "total_size": .int(raw.count),
            ])
            link.send(
                .extended(id, answer.encoded + raw[start..<min(start + Self.infoPart, raw.count)]))
        case 1:
            guard info == nil, let size = infoSize, infoAsked[part] != nil,
                data.count - end == min(Self.infoPart, size - part * Self.infoPart)
            else { return }
            infoParts[part] = Array(data[end...])
            let count = (size - 1) / Self.infoPart + 1
            guard infoParts.count == count else { return }
            let raw = (0..<count).flatMap { infoParts[$0] ?? [] }
            infoParts = [:]
            infoAsked = [:]
            infoSize = nil
            guard InfoHash(of: raw) == hash, let info = TorrentInfo(raw) else { return }
            learned(info)
            start(knowing: info)
        case 2: infoAsked[part] = nil
        default: break
        }
    }

    /// The magnet link became a real torrent.
    private func start(knowing info: TorrentInfo) {
        if let disk { Task { await disk.makeEmptyFiles() } }
        for link in Array(links.values) {
            if let early = link.earlyPieces {
                guard let pieces = PieceSet(info.pieces, early) else {
                    link.end()
                    continue
                }
                link.pieces = pieces
            }
            for piece in link.earlyHaves {
                if link.pieces == nil { link.pieces = PieceSet(info.pieces) }
                link.pieces?.insert(piece)
            }
            link.earlyPieces = nil
            link.earlyHaves = []
            if let pieces = link.pieces { picker?.seen(pieces) }
            updateWish(link)
        }
    }

    private func askForInfo(_ now: Date) {
        guard info == nil else { return }
        let able = links.values.filter {
            $0.extensions["ut_metadata"] != nil && (1...Self.largestInfo).contains($0.infoSize ?? 0)
        }
        if infoSize == nil || !able.contains(where: { $0.infoSize == infoSize }) {
            // Another one may tell the truth.
            infoSize = able.randomElement()?.infoSize
            infoParts = [:]
            infoAsked = [:]
        }
        guard let size = infoSize else { return }
        var askers = able.filter { $0.infoSize == size }.shuffled()
        for part in 0..<(size - 1) / Self.infoPart + 1 where infoParts[part] == nil {
            if let asked = infoAsked[part], now.timeIntervalSince(asked) < 8 { continue }
            guard let link = askers.popLast(), let id = link.extensions["ut_metadata"] else { return }
            infoAsked[part] = now
            link.send(
                .extended(id, Bencode.dict(["msg_type": .int(0), "piece": .int(part)]).encoded))
        }
    }

    /// Tells others about each other.
    private func exchange(_ now: Date) {
        guard info?.isPrivate == false, now.timeIntervalSince(lastExchange) >= 60 else { return }
        lastExchange = now
        let known = Set(
            links.values.filter { $0.hello != nil }.compactMap { $0.isIncoming ? $0.listens : $0.address })
        for link in links.values {
            guard let id = link.extensions["ut_pex"] else { continue }
            let mine = Set([link.address, link.listens].compactMap(\.self))
            let added = known.subtracting(link.knownToThem).subtracting(mine).prefix(50)
            let gone = link.knownToThem.subtracting(known).prefix(50)
            guard !added.isEmpty || !gone.isEmpty else { continue }
            link.knownToThem.formUnion(added)
            link.knownToThem.subtract(gone)
            let addresses = added.compactMap(\.compact)
            link.send(
                .extended(
                    id,
                    Bencode.dict([
                        "added": .bytes(addresses.flatMap(\.self)),
                        "added.f": .bytes(Array(repeating: 0, count: addresses.count)),
                        "dropped": .bytes(gone.compactMap(\.compact).flatMap(\.self)),
                    ]).encoded))
        }
    }

    // MARK: Trackers

    private func announce(_ event: TrackerRequest.Event) {
        for line in trackers where event != .stopped || line.isWorking == true { announce(line, event) }
    }

    private func announce(_ line: TrackerLine, _ event: TrackerRequest.Event) {
        guard let url = line.urls.first else { return }
        line.call?.cancel()
        let call = TrackerCall(engine.way)
        line.call = call
        line.next = .distantFuture
        let left = picker.map { $0.info.size - $0.haveSize }
        let request = TrackerRequest(
            hash: hash, id: engine.id, port: engine.port, uploaded: record.uploaded,
            downloaded: record.downloaded, left: left ?? 1, event: event, key: engine.key)
        call.ask(url, request) { [weak self] answer in
            line.call = nil
            guard let self, event != .stopped else { return }
            if let answer, answer.failure == nil {
                line.isWorking = true
                line.note = nil
                line.failures = 0
                line.next = .now + Double(answer.interval)
                add(answer.peers)
            } else {
                line.note = answer?.failure
                line.isWorking = false
                line.failures += 1
                // The next address of the group, and after all of them a longer and longer pause.
                line.urls.append(line.urls.removeFirst())
                let rounds = line.failures / max(line.urls.count, 1)
                line.next = .now + (rounds == 0 ? 1 : min(30 * pow(2, Double(rounds)), 3600))
            }
        }
    }

    // MARK: Time

    /// Four times a second.
    func quarter() {
        guard isRunning else { return }
        for link in links.values {
            if !link.uploads.isEmpty { serve(link) }
            ask(link)
        }
    }

    /// Once a second.
    func tick(_ now: Date) {
        guard isRunning else { return }
        for line in trackers where line.call == nil && line.next <= now {
            announce(line, line.isWorking == nil ? .started : .none)
        }
        if engine.usesNodes, info?.isPrivate != true,
            now.timeIntervalSince(lastSearch) > (links.count < 5 ? 60 : 600)
        {
            lastSearch = now
            engine.nodes.search(hash, port: engine.port) { [weak self] in self?.add($0) }
        }
        for link in Array(links.values) { lookAt(link, now) }
        askForInfo(now)
        choose(now)
        exchange(now)
        call(now)
        checkRatio()
    }

    private func lookAt(_ link: PeerLink, _ now: Date) {
        if isDone, link.isSeed { return link.end() }
        if link.hello == nil, now.timeIntervalSince(link.since) > 20 { return link.end() }
        if now.timeIntervalSince(link.lastHeard) > 150 { return link.end() }
        if now.timeIntervalSince(link.lastSent) > 100 { link.send(.keepAlive) }
        let late = link.requests.filter { now.timeIntervalSince($0.value) > Self.patience }
        if !late.isEmpty, now.timeIntervalSince(link.lastData) > Self.patience {
            picker?.giveBack(link.requests.keys)
            link.requests = [:]
            // Somebody else may be faster.
            if links.count > Self.mostLinks / 2 { link.end() }
        }
    }

    private func checkRatio() {
        guard isDone, !sharesFurther, let most = engine.settings.ratio, let size = picker?.wantedSize,
            size > 0
        else { return }
        // What was there before counts, too: otherwise a torrent that was only checked would never stop.
        guard Double(record.uploaded) >= most * Double(max(size, record.downloaded)) else { return }
        record.isOver = true
        rest()
    }

    // MARK: For the window

    func state(withDetails: Bool) -> TorrentState {
        var state = TorrentState(hash: hash)
        state.name = record.source.name
        state.failure = failure
        state.folder = record.folder
        state.isInOrder = record.isInOrder
        state.added = record.added
        state.downloaded = record.downloaded
        state.uploaded = record.uploaded
        state.magnet = record.source.magnet
        state.isPrivate = info?.isPrivate == true
        if let root = record.root { state.root = root }
        if let picker {
            state.size = picker.wantedSize
            state.done = picker.doneSize
        }
        state.checked = info.map { Double(checkedPieces) / Double($0.pieces) } ?? 0
        if isRunning {
            state.down = down.speed(now: engine.time)
            state.up = up.speed(now: engine.time)
            state.peers = links.values.count { $0.hello != nil }
            state.seeds = links.values.count { $0.isSeed }
        }
        state.status =
            if failure != nil { .failed } else if isChecking { .checking } else if record.isOver {
                .done
            } else if record
                .isPaused
            { isDone ? .done : .paused } else if !engine.way.isOpen { .noVPN } else if !isRunning {
                .waiting
            } else if info == nil { .findingInfo } else { isDone ? .sharing : .loading }
        guard withDetails else { return state }
        if let picker {
            state.files = zip(picker.info.files, picker.priorities).map { file, priority in
                TorrentState.File(
                    path: file.path, size: file.size, done: picker.done(of: file), priority: priority)
            }
        }
        state.trackers = trackers.map { line in
            TorrentState.Tracker(
                host: line.urls.first.flatMap { URL(string: $0)?.host() } ?? "", isWorking: line.isWorking,
                note: line.note)
        }
        return state
    }
}
