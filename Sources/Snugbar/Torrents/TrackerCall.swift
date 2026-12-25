import Foundation
import Network
import SnugbarCore

/// One question to one tracker. Own connections and not `URLSession`, because those can be tied to the VPN.
@MainActor
final class TrackerCall {
    private static let patience: TimeInterval = 20
    private static let mostRedirects = 3

    private let way: NetWay
    private var connection: NWConnection?
    private var timer: Timer?
    private var retry: Timer?
    private var done: ((TrackerAnswer?) -> Void)?
    private var redirects = 0

    init(_ way: NetWay) { self.way = way }

    /// - Parameter done: nil when nobody answered.
    func ask(_ address: String, _ request: TrackerRequest, _ done: @escaping (TrackerAnswer?) -> Void) {
        self.done = done
        timer = Timer.scheduledTimer(withTimeInterval: Self.patience, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish(nil) }
        }
        guard way.isOpen, let url = URL(string: address), let host = url.host() else { return finish(nil) }
        switch url.scheme?.lowercased() {
        case "udp": udp(host, url.port ?? 80, request)
        case "http", "https":
            http(url, address + (address.contains("?") ? "&" : "?") + request.query)
        default: finish(nil)
        }
    }

    func cancel() {
        done = nil
        finish(nil)
    }

    private func finish(_ answer: TrackerAnswer?) {
        timer?.invalidate()
        retry?.invalidate()
        connection?.cancel()
        connection = nil
        let done = done
        self.done = nil
        done?(answer)
    }

    private func open(
        _ host: String, _ port: Int, _ parameters: NWParameters, _ ready: @escaping @MainActor () -> Void
    ) {
        connection?.cancel()
        guard let port = UInt16(exactly: port).flatMap(NWEndpoint.Port.init) else { return finish(nil) }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: parameters)
        self.connection = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            MainActor.assumeIsolated {
                guard let self, let connection, self.connection === connection else { return }
                switch state {
                case .ready: self.way.mayAsk(connection) ? ready() : self.finish(nil)
                case .failed, .waiting: self.finish(nil)
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    // MARK: HTTP

    private func http(_ url: URL, _ address: String) {
        let isSecure = url.scheme?.lowercased() == "https"
        guard let host = url.host(), let start = address.range(of: "://"),
            // A line break would end the question early.
            !address.unicodeScalars.contains(where: { $0.value <= 32 || $0.value > 126 })
        else { return finish(nil) }
        let rest = address[start.upperBound...]
        let path = rest.firstIndex(where: { $0 == "/" || $0 == "?" }).map { String(rest[$0...]) } ?? "/"
        let port = url.port ?? (isSecure ? 443 : 80)
        open(host, port, way.tcp(isSecure: isSecure)) { [weak self] in
            let text =
                "GET \(path.hasPrefix("/") ? path : "/" + path) HTTP/1.1\r\n"
                + "Host: \(host)\(url.port.map { ":\($0)" } ?? "")\r\n"
                + "User-Agent: Snugbar\r\nAccept: */*\r\nConnection: close\r\n\r\n"
            self?.connection?.send(content: Data(text.utf8), completion: .contentProcessed { _ in })
            self?.read([])
        }
    }

    private func read(_ before: [UInt8]) {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65_536) {
            [weak self] data, _, isClosed, error in
            MainActor.assumeIsolated {
                guard let self, self.done != nil else { return }
                let all = before + (data ?? Data())
                if let answer = HTTPAnswer(all, isClosed: isClosed) { return self.got(answer) }
                guard error == nil, !isClosed, all.count < HTTPAnswer.largest else { return self.finish(nil) }
                self.read(all)
            }
        }
    }

    private func got(_ answer: HTTPAnswer) {
        if (300..<400).contains(answer.status), let target = answer.location, let url = URL(string: target),
            ["http", "https"].contains(url.scheme?.lowercased()), redirects < Self.mostRedirects
        {
            redirects += 1
            return http(url, target)
        }
        // Some trackers explain what is wrong with an error number.
        finish(TrackerAnswer(http: answer.body) ?? TrackerAnswer(failure: "HTTP \(answer.status)"))
    }

    // MARK: UDP

    private func udp(_ host: String, _ port: Int, _ request: TrackerRequest) {
        let number = Int.random(in: 0...0x7FFF_FFFF)
        open(host, port, way.udp()) { [weak self] in
            self?.send(TrackerRequest.connect(number))
            self?.listen { data in
                guard let ticket = TrackerRequest.ticket(data, for: number) else { return false }
                let next = Int.random(in: 0...0x7FFF_FFFF)
                self?.send(request.announce(ticket, next))
                self?.listen { data in
                    guard let answer = TrackerAnswer(udp: data, for: next) else { return false }
                    self?.finish(answer)
                    return true
                }
                return true
            }
        }
    }

    /// Such messages can get lost, so they are sent again.
    private func send(_ data: [UInt8]) {
        retry?.invalidate()
        connection?.send(content: Data(data), completion: .contentProcessed { _ in })
        retry = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.connection?.send(content: Data(data), completion: .contentProcessed { _ in })
            }
        }
    }

    private func listen(_ take: @escaping @MainActor ([UInt8]) -> Bool) {
        connection?.receiveMessage { [weak self] data, _, _, error in
            MainActor.assumeIsolated {
                guard let self, self.done != nil else { return }
                guard error == nil else { return self.finish(nil) }
                if !take(Array(data ?? Data())) { self.listen(take) }
            }
        }
    }
}
