import Foundation

/// Lets through only so many bytes per second.
public struct SpeedLimit: Sendable {
    /// Bytes per second. Nil is no limit.
    public var rate: Int? { didSet { if rate != oldValue { stock = min(stock, most) } } }
    private var stock = 0.0
    private var last: Double?
    private var most: Double { max(Double(rate ?? 0), Double(TorrentInfo.block)) }

    public init(_ rate: Int? = nil) { self.rate = rate }

    public mutating func take(_ bytes: Int, now: Double) -> Bool {
        guard let rate else { return true }
        // The first one may go at once.
        let passed = last.map { min(max(now - $0, 0), 1) } ?? 1
        last = now
        stock = min(stock + passed * Double(rate), most)
        guard stock >= min(Double(bytes), most) else { return false }
        stock -= Double(bytes)
        return true
    }

    public mutating func giveBack(_ bytes: Int) {
        if rate != nil { stock = min(stock + Double(bytes), most) }
    }
}

/// Bytes per second over the last moments.
public struct SpeedMeter: Sendable {
    static let window = 5.0
    private var steps: [(time: Double, bytes: Int)] = []
    public init() {}

    public mutating func add(_ bytes: Int, now: Double) {
        if let last = steps.last, now - last.time < 0.5 {
            steps[steps.count - 1].bytes += bytes
        } else {
            steps.append((now, bytes))
        }
        steps.removeAll { now - $0.time > Self.window }
    }
    public func speed(now: Double) -> Int {
        let recent = steps.filter { now - $0.time <= Self.window }
        return Int(Double(recent.reduce(0) { $0 + $1.bytes }) / Self.window)
    }
}

public enum TorrentStatus: String, Codable, Sendable {
    /// The names and sizes of its files aren't known yet.
    case findingInfo
    case checking, waiting, loading, sharing, paused
    case done
    /// Everything stands still: the VPN isn't connected.
    case noVPN
    case failed
}

public enum TorrentFailure: String, Error, Codable, Sendable { case noRoom, notWritable, filesMissing }

/// What the window shows of one torrent.
public struct TorrentState: Codable, Equatable, Identifiable, Sendable {
    public struct File: Codable, Equatable, Sendable {
        public var path: String
        public var size: Int
        public var done: Int
        public var priority: FilePriority
        public init(path: String, size: Int, done: Int, priority: FilePriority) {
            self.path = path
            self.size = size
            self.done = done
            self.priority = priority
        }
    }
    public struct Tracker: Codable, Equatable, Sendable {
        public var host: String
        public var isWorking: Bool?
        public var note: String?
        public init(host: String, isWorking: Bool? = nil, note: String? = nil) {
            self.host = host
            self.isWorking = isWorking
            self.note = note
        }
    }

    public var hash: InfoHash
    public var name = ""
    public var status = TorrentStatus.paused
    public var failure: TorrentFailure?
    /// Bytes of the chosen files.
    public var size = 0
    public var done = 0
    /// While the files are checked, from 0 to 1.
    public var checked = 0.0
    public var down = 0
    public var up = 0
    public var downloaded = 0
    public var uploaded = 0
    public var peers = 0
    public var seeds = 0
    public var folder = ""
    /// The file or folder in it. Nil until it is known.
    public var root: String?
    public var isInOrder = false
    public var added = Date.now
    public var magnet = ""
    public var isPrivate = false
    /// Only of the one that is open.
    public var files: [File]?
    public var trackers: [Tracker]?

    public var id: InfoHash { hash }
    public init(hash: InfoHash) { self.hash = hash }

    public var progress: Double { size > 0 ? min(Double(done) / Double(size), 1) : 0 }
    /// Files that were there before count, too.
    public var ratio: Double {
        let most = max(size, downloaded)
        return most > 0 ? Double(uploaded) / Double(most) : 0
    }
    public var secondsLeft: Int? { status == .loading && down > 0 ? (size - done) / down : nil }
    public var isActive: Bool { [.findingInfo, .checking, .loading, .sharing].contains(status) }
}

public struct EngineSettings: Codable, Equatable, Sendable {
    /// Bytes per second.
    public var down: Int?
    public var up: Int?
    /// Nil never stops by itself.
    public var ratio: Double?
    public var atOnce = 3
    public var onlyVPN = false
    /// Without trackers. Off for those who only use private ones.
    public var usesDHT = true
    public init() {}
}

/// From Snugbar to the process that loads.
public enum TorrentCommand: Codable, Equatable, Sendable {
    case settings(EngineSettings)
    case add(TorrentSource, folder: String, priorities: [FilePriority]?, isInOrder: Bool, isPaused: Bool)
    case start(InfoHash)
    case pause(InfoHash)
    /// The files stay. Only Snugbar itself moves files to the Trash.
    case remove(InfoHash)
    case choose(InfoHash, files: [Int], FilePriority)
    case inOrder(InfoHash, Bool)
    case check(InfoHash)
    case ask(InfoHash)
    case look(InfoHash?)
}

/// And back.
public struct TorrentReport: Codable, Equatable, Sendable {
    public var torrents: [TorrentState] = []
    public var hasVPN = false
    public init() {}
}

public struct TorrentSettings: Codable, Equatable, Sendable {
    /// KB per second. 0 is no limit.
    public static let speeds = [0, 50, 100, 250, 500, 1000, 2000, 5000, 10_000, 25_000]
    /// Percent. 0 goes on until the user stops it.
    public static let ratios = [50, 100, 150, 200, 300, 0]
    public static let counts = [1, 2, 3, 5, 10]

    private static let usualTimes = AwakeRule(.schedule)

    public var isOn = false
    /// Nil is Downloads.
    public var folder: String?
    public var down = 0
    public var up = 100
    public var ratio = 100
    public var atOnce = 3
    /// The slow speed counts now, by hand.
    public var isSlow = false
    public var slowDown = 500
    public var slowUp = 50
    /// The slow speed also counts at these times.
    public var hasSlowTimes = false
    public var slowTimes = usualTimes
    public var onlyVPN = false
    public var usesDHT = true
    public var staysAwake = true
    public var tellsWhenDone = true

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func flag(_ key: CodingKeys, _ usual: Bool) -> Bool {
            (try? values.decode(Bool.self, forKey: key)) ?? usual
        }
        isOn = flag(.isOn, isOn)
        folder = try? values.decode(String.self, forKey: .folder)
        down = values.one(of: Self.speeds, .down) ?? down
        up = values.one(of: Self.speeds, .up) ?? up
        ratio = values.one(of: Self.ratios, .ratio) ?? ratio
        atOnce = values.one(of: Self.counts, .atOnce) ?? atOnce
        isSlow = flag(.isSlow, isSlow)
        slowDown = values.one(of: Self.speeds, .slowDown) ?? slowDown
        slowUp = values.one(of: Self.speeds, .slowUp) ?? slowUp
        hasSlowTimes = flag(.hasSlowTimes, hasSlowTimes)
        if let times = try? values.decode(AwakeRule.self, forKey: .slowTimes), times.kind == .schedule {
            slowTimes = times
        }
        // A damaged value never lets the traffic out beside the VPN.
        onlyVPN =
            values.contains(.onlyVPN) ? (try? values.decode(Bool.self, forKey: .onlyVPN)) ?? true : false
        usesDHT = flag(.usesDHT, usesDHT)
        staysAwake = flag(.staysAwake, staysAwake)
        tellsWhenDone = flag(.tellsWhenDone, tellsWhenDone)
    }

    public func isSlowNow(_ now: Date, calendar: Calendar = .current) -> Bool {
        isSlow
            || hasSlowTimes
                && slowTimes.fits(AwakeFacts(), isBusy: false, now: now, calendar: calendar)
    }

    public func engine(now: Date, calendar: Calendar = .current) -> EngineSettings {
        func bytes(_ speed: Int) -> Int? { speed == 0 ? nil : speed * 1000 }
        let isSlow = isSlowNow(now, calendar: calendar)
        var engine = EngineSettings()
        engine.down = bytes(isSlow ? slowDown : down)
        engine.up = bytes(isSlow ? slowUp : up)
        engine.ratio = ratio == 0 ? nil : Double(ratio) / 100
        engine.atOnce = atOnce
        engine.onlyVPN = onlyVPN
        engine.usesDHT = usesDHT
        return engine
    }
}
