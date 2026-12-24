import Darwin
import Foundation
import SnugbarCore

/// One look at the Mac. Everything here can be read without permission.
struct StatsSample: Sendable {
    let date: Date
    let ticks: ProcessorTicks?
    /// Used share of the memory.
    let memory: Double?
    let network: NetworkBytes
}

struct BusyApp: Identifiable, Equatable, Sendable {
    let id: Int32
    let name: String
    /// Share of one processor core.
    let load: Double
}

@MainActor
protocol StatsReading: AnyObject {
    func sample() -> StatsSample
    /// The busiest programs since the last call. Costly, so only while someone looks.
    func busiest() async -> [BusyApp]
}

final class StatsReader: StatsReading {
    private var times: ProcessTimes?
    /// Asking macOS for a name costs more than everything else here, so each is asked once.
    private var names: [UInt16: String] = [:]

    func sample() -> StatsSample {
        StatsSample(date: .now, ticks: Self.ticks(), memory: Self.memory(), network: network())
    }

    func busiest() async -> [BusyApp] {
        let earlier = times
        let now = await Task.detached(priority: .utility) { ProcessTimes.read() }.value
        times = now
        guard let earlier else { return [] }
        return now.busiest(since: earlier)
    }

    private static func ticks() -> ProcessorTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks
        return ProcessorTicks(busy: [user, system, nice], idle: idle)
    }

    /// Counted as Activity Monitor does: apps, wired and compressed.
    private static func memory() -> Double? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let apps = Double(info.internal_page_count) - Double(info.purgeable_count)
        let pages = max(apps, 0) + Double(info.wire_count) + Double(info.compressor_page_count)
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        return min(pages * Double(getpagesize()) / total, 1)
    }

    /// Wi-Fi and cables. A VPN would count the same bytes twice.
    private func network() -> NetworkBytes {
        var name: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&name, 6, nil, &length, nil, 0) == 0 else { return NetworkBytes([:]) }
        // A connection may appear between the two calls.
        length += 4096
        var data = [UInt8](repeating: 0, count: length)
        guard sysctl(&name, 6, &data, &length, nil, 0) == 0 else { return NetworkBytes([:]) }
        var counts: [String: NetworkBytes.Count] = [:]
        var seen: [UInt16: String] = [:]
        data.withUnsafeBytes { bytes in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let info = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    let name = names[info.ifm_index] ?? Self.name(of: info.ifm_index)
                    seen[info.ifm_index] = name
                    if let name, name.hasPrefix("en") {
                        counts[name] = NetworkBytes.Count(
                            received: info.ifm_data.ifi_ibytes, sent: info.ifm_data.ifi_obytes)
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        // Forgets connections that are gone, because their number can be given again.
        names = seen
        return NetworkBytes(counts)
    }

    private static func name(of index: UInt16) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        guard if_indextoname(UInt32(index), &buffer) != nil else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

/// How much processor time each program of the user has used so far.
struct ProcessTimes: Sendable {
    private let date: Date
    private let nanoseconds: [Int32: UInt64]

    static func read() -> ProcessTimes {
        var scale = mach_timebase_info()
        mach_timebase_info(&scale)
        var ids = [pid_t](repeating: 0, count: 8192)
        let count = Int(proc_listallpids(&ids, Int32(ids.count * MemoryLayout<pid_t>.size)))
        var found: [Int32: UInt64] = [:]
        for id in ids.prefix(max(count, 0)) where id > 0 {
            var info = proc_taskinfo()
            let size = Int32(MemoryLayout<proc_taskinfo>.size)
            // Programs of the system refuse this, and stay out of the list.
            guard proc_pidinfo(id, PROC_PIDTASKINFO, 0, &info, size) == size else { continue }
            found[id] =
                (info.pti_total_user + info.pti_total_system) / UInt64(scale.denom) * UInt64(scale.numer)
        }
        return ProcessTimes(date: .now, nanoseconds: found)
    }

    func busiest(since earlier: ProcessTimes) -> [BusyApp] {
        let passed = date.timeIntervalSince(earlier.date) * 1e9
        guard passed > 0 else { return [] }
        let loads = nanoseconds.compactMap { id, time -> (Int32, Double)? in
            guard let before = earlier.nanoseconds[id], time > before else { return nil }
            return (id, Double(time - before) / passed)
        }
        return loads.sorted { $0.1 > $1.1 }.prefix(5).map { id, load in
            BusyApp(id: id, name: Self.name(of: id), load: load)
        }
    }

    private static func name(of id: Int32) -> String {
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(id, &path, UInt32(path.count)) > 0 else { return "\(id)" }
        let text = String(decoding: path.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return (text as NSString).lastPathComponent
    }
}
