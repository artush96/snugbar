import Darwin
import Foundation
import Network
import SnugbarCore

/// How torrents get to the internet. With "only over a VPN" every connection is tied to it, so nothing goes beside it.
@MainActor
final class NetWay {
    private let monitor = NWPathMonitor()
    private(set) var vpn: NWInterface?
    var onlyVPN = false
    /// Only for tests.
    private let allowsHome: Bool

    init(allowsHome: Bool = false) { self.allowsHome = allowsHome }

    var isOpen: Bool { !onlyVPN || vpn != nil }

    /// - Returns: whether the way is another one now, so all connections have to be made again.
    func look() -> Bool {
        let names = Self.tunnels()
        let next = monitor.currentPath.availableInterfaces.first { names.contains($0.name) }
        defer { vpn = next }
        return onlyVPN && next?.name != vpn?.name
    }

    /// A torrent names its trackers. It must not make Snugbar ask the router or a server on this Mac.
    func mayAsk(_ connection: NWConnection) -> Bool {
        if allowsHome { return true }
        guard case .hostPort(let host, _) = connection.currentPath?.remoteEndpoint else { return false }
        return switch host {
        case .ipv4(let address): PeerAddress.isUsable(Array(address.rawValue))
        case .ipv6(let address): PeerAddress.isUsable(Array(address.rawValue))
        default: false
        }
    }

    func start() { monitor.start(queue: .main) }
    func stop() { monitor.cancel() }

    func tcp(isSecure: Bool = false) -> NWParameters {
        let options = NWProtocolTCP.Options()
        options.connectionTimeout = 12
        options.noDelay = true
        return bound(NWParameters(tls: isSecure ? NWProtocolTLS.Options() : nil, tcp: options))
    }
    func udp() -> NWParameters { bound(NWParameters(dtls: nil, udp: NWProtocolUDP.Options())) }

    private func bound(_ way: NWParameters) -> NWParameters {
        if onlyVPN {
            way.requiredInterface = vpn
            // A relay or proxy would be another way out.
            way.preferNoProxies = true
        }
        return way
    }

    /// macOS always has a few tunnels of its own. Only a VPN gives them an ordinary address.
    static func tunnels() -> Set<String> {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var names: Set<String> = []
        var next = list
        while let entry = next {
            next = entry.pointee.ifa_next
            let name = String(cString: entry.pointee.ifa_name)
            guard entry.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_INET),
                entry.pointee.ifa_flags & UInt32(IFF_UP) != 0,
                ["utun", "ipsec", "ppp", "tap", "tun"].contains(where: name.hasPrefix)
            else { continue }
            names.insert(name)
        }
        return names
    }
}

/// A port for short messages to and from many others.
@MainActor
final class DatagramPort {
    private var handle: Int32 = -1
    private var source: (any DispatchSourceRead)?
    var onMessage: (([UInt8], PeerAddress) -> Void)?

    /// - Parameter interface: nil is any.
    func open(_ port: Int, interface: Int?) -> Bool {
        close()
        let next = socket(AF_INET, SOCK_DGRAM, 0)
        guard next >= 0 else { return false }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(truncatingIfNeeded: port).bigEndian
        var tie = UInt32(interface ?? 0)
        let size = socklen_t(MemoryLayout<UInt32>.size)
        let isTied =
            interface == nil || setsockopt(next, IPPROTO_IP, IP_BOUND_IF, &tie, size) == 0
        let isBound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(next, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
        // Without the tie the messages would go beside the VPN.
        guard isTied, isBound, fcntl(next, F_SETFL, O_NONBLOCK) == 0 else {
            Darwin.close(next)
            return false
        }
        handle = next
        let source = DispatchSource.makeReadSource(fileDescriptor: next, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.read() } }
        source.setCancelHandler { Darwin.close(next) }
        source.resume()
        self.source = source
        return true
    }

    func close() {
        source?.cancel()
        source = nil
        handle = -1
    }

    private func read() {
        var buffer = [UInt8](repeating: 0, count: 2048)
        // Not endless: the rest has a turn, too.
        for _ in 0..<64 where handle >= 0 {
            var from = sockaddr_in()
            var size = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &from) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(handle, &buffer, buffer.count, 0, $0, &size)
                }
            }
            guard count > 0 else { return }
            var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            inet_ntop(AF_INET, &from.sin_addr, &text, socklen_t(INET_ADDRSTRLEN))
            let host = String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            guard let address = PeerAddress(host: host, port: Int(UInt16(bigEndian: from.sin_port)))
            else { continue }
            onMessage?(Array(buffer[..<count]), address)
        }
    }

    func send(_ data: [UInt8], to target: PeerAddress) {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(truncatingIfNeeded: target.port).bigEndian
        guard handle >= 0, inet_pton(AF_INET, target.host, &address.sin_addr) == 1 else { return }
        _ = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(handle, data, data.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
    }
}
