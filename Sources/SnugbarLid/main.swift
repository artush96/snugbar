import Foundation
import IOKit
import Security
import SnugbarCore

// Started by macOS when Snugbar asks, after the user allowed it in System Settings. It can turn sleep off and on, and
// ends when nobody needs it.

/// Everything happens on this queue.
let queue = DispatchQueue(label: "lid")

private func power(_ name: String) -> Bool {
    let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    defer { IOObjectRelease(root) }
    let value = IORegistryEntryCreateCFProperty(root, name as CFString, kCFAllocatorDefault, 0)
    return value?.takeRetainedValue() as? Bool == true
}

private func pmset(_ arguments: String...) -> Bool {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/pmset")
    process.arguments = arguments
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    let ended = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in ended.signal() }
    guard (try? process.run()) != nil, ended.wait(timeout: .now() + 10) == .success else { return false }
    return process.terminationStatus == 0
}

final class LidService: NSObject, NSXPCListenerDelegate, LidHelping, @unchecked Sendable {
    /// Seconds without anyone connected.
    private static let patience = 20

    private let lock: LidLock
    private let requirement: String
    private var connections = 0
    private var holder: ObjectIdentifier?
    private var idle = 0

    init(program: String, requirement: String) {
        self.requirement = requirement
        // Only the system may write here.
        let mark = "/var/db/\(program).lid"
        lock = LidLock(
            LidLock.Mac(
                isSleepOff: { power("SleepDisabled") },
                setSleepOff: { pmset("-a", "disablesleep", $0 ? "1" : "0") },
                isLidClosed: { power("AppleClamshellState") },
                sleepNow: { _ = pmset("sleepnow") },
                hasMark: { access(mark, F_OK) == 0 },
                setMark: {
                    $0 ? FileManager.default.createFile(atPath: mark, contents: nil) : unlink(mark) == 0
                }
            ))
        super.init()
        queue.sync { lock.cleanUp() }
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.setCodeSigningRequirement(requirement)
        connection.exportedInterface = NSXPCInterface(with: LidHelping.self)
        connection.exportedObject = self
        let id = ObjectIdentifier(connection)
        queue.async { self.connections += 1 }
        // Also when Snugbar crashed or was forced to quit.
        connection.invalidationHandler = { queue.async { self.left(id) } }
        connection.interruptionHandler = { [weak connection] in connection?.invalidate() }
        connection.resume()
        return true
    }

    private func left(_ id: ObjectIdentifier) {
        connections -= 1
        guard holder == id else { return }
        holder = nil
        lock.release()
    }

    func hold(isAtDesk: Bool, reply: @escaping @Sendable (Bool) -> Void) {
        guard let id = NSXPCConnection.current().map(ObjectIdentifier.init) else { return reply(false) }
        queue.async {
            self.holder = id
            reply(self.lock.hold(isAtDesk: isAtDesk, now: Self.now))
        }
    }

    func release(reply: @escaping @Sendable () -> Void) {
        queue.async {
            self.holder = nil
            self.lock.release()
            reply()
        }
    }

    /// Also counts while the Mac sleeps, and doesn't follow the clock.
    private static var now: TimeInterval { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 }

    func tick() {
        lock.check(now: Self.now)
        idle = connections > 0 || lock.isHeld ? 0 : idle + 5
        if idle >= Self.patience { exit(0) }
    }

    func end() -> Never {
        lock.release()
        exit(0)
    }
}

private func ownTeam() -> String? {
    var code: SecCode?
    var file: SecStaticCode?
    var info: CFDictionary?
    guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
        SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
        SecCodeCopySigningInformation(file, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
            == errSecSuccess
    else { return nil }
    return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
}

// Without a signature nobody can be told apart, so nobody is served.
guard getuid() == 0, CommandLine.arguments.count == 2, let team = ownTeam(),
    let requirement = LidRules.requirement(program: CommandLine.arguments[1], team: team)
else { exit(0) }
let program = CommandLine.arguments[1]
let service = LidService(program: program, requirement: requirement)
let listener = NSXPCListener(machServiceName: program + ".lid")
listener.delegate = service
listener.resume()
let timer = DispatchSource.makeTimerSource(queue: queue)
timer.schedule(deadline: .now() + 5, repeating: 5)
timer.setEventHandler { service.tick() }
timer.resume()
signal(SIGTERM, SIG_IGN)
let end = DispatchSource.makeSignalSource(signal: SIGTERM, queue: queue)
end.setEventHandler { service.end() }
end.resume()
dispatchMain()
