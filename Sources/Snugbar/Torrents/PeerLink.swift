import Foundation
import Network
import SnugbarCore

/// The connection to one other person who shares.
@MainActor
final class PeerLink {
    /// More that waits to be sent only fills the memory.
    private static let mostWaiting = 512 << 10

    let address: PeerAddress?
    let isIncoming: Bool
    private let connection: NWConnection
    private var inbox = PeerInbox()
    private(set) var isEnded = false
    private(set) var hello: PeerHello?
    private var waiting = 0

    var onHello: ((PeerHello) -> Void)?
    var onMessage: ((PeerMessage) -> Void)?
    var onEnd: (() -> Void)?

    // What we know about each other.
    var pieces: PieceSet?
    /// Came before the size of the torrent was known.
    var earlyPieces: [UInt8]?
    var earlyHaves: [Int] = []
    var weChoke = true
    var weWant = false
    var theyChoke = true
    var theyWant = false
    var requests: [BlockID: Date] = [:]
    var uploads: [BlockID] = []
    var extensions: [String: Int] = [:]
    var infoSize: Int?
    /// Where others can reach it, when it came to us.
    var listens: PeerAddress?
    var down = SpeedMeter()
    var up = SpeedMeter()
    var lastHeard = Date.now
    var lastData = Date.now
    var lastSent = Date.now
    let since = Date.now
    var knownToThem: Set<PeerAddress> = []
    var isSeed: Bool { pieces?.isFull == true }
    var hasRoom: Bool { waiting < Self.mostWaiting }

    init(_ connection: NWConnection, address: PeerAddress?, isIncoming: Bool) {
        self.connection = connection
        self.address = address
        self.isIncoming = isIncoming
    }

    /// - Parameter hello: said first by the one who calls.
    func start(_ hello: PeerHello?) {
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self, !self.isEnded else { return }
                switch state {
                case .ready:
                    if let hello { self.send(hello.encoded) }
                    self.read()
                case .failed, .cancelled, .waiting: self.end()
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    func end() {
        guard !isEnded else { return }
        isEnded = true
        connection.stateUpdateHandler = nil
        connection.cancel()
        let onEnd = onEnd
        onHello = nil
        onMessage = nil
        self.onEnd = nil
        onEnd?()
    }

    func send(_ message: PeerMessage) { send(message.encoded) }

    func send(_ data: [UInt8]) {
        guard !isEnded else { return }
        waiting += data.count
        lastSent = .now
        connection.send(
            content: Data(data),
            completion: .contentProcessed { [weak self] error in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.waiting -= data.count
                    if error != nil { self.end() }
                }
            })
    }

    private func read() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256 << 10) {
            [weak self] data, _, isClosed, error in
            MainActor.assumeIsolated {
                guard let self, !self.isEnded else { return }
                if let data, !data.isEmpty {
                    self.lastHeard = .now
                    self.inbox.add(Array(data))
                    guard self.take() else { return self.end() }
                }
                guard error == nil, !isClosed, !self.isEnded else { return self.end() }
                self.read()
            }
        }
    }

    /// - Returns: false when it isn't what we agreed on.
    private func take() -> Bool {
        if hello == nil {
            guard let data = inbox.take(PeerHello.length) else { return true }
            guard let hello = PeerHello(data) else { return false }
            self.hello = hello
            onHello?(hello)
        }
        do {
            while !isEnded, let message = try inbox.next() { onMessage?(message) }
            return true
        } catch {
            return false
        }
    }
}
