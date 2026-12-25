import AppKit
import SnugbarCore

/// The Dock of macOS, as Snugbar's Dock needs it. Tests replace it.
@MainActor
protocol AppleDocking: AnyObject {
    func items() -> [DockItem]
    /// The number or word on an app, by the path of the app.
    func badges() async -> [String: String]
    /// Can be called again when our Dock moves.
    /// - Returns: false when nothing was changed.
    func hide(from side: DockSide) -> Bool
    func giveBack()
    /// Leaves it hidden for a new version of Snugbar that starts at once.
    func handOver()
}

/// The only place that changes Apple's Dock. The settings from before are saved first, and a process of its own gives them
/// back when Snugbar ends without doing so.
struct AppleDockSwitch: Sendable {
    static let argument = "--dock-guard"
    private static let domain = "com.apple.dock"
    private static let hides = "autohide"
    private static let delay = "autohide-delay"
    private static let side = "orientation"

    /// Exists only while Apple's Dock is hidden by us.
    let file: URL
    var read: @Sendable (String) -> Any? = {
        CFPreferencesAppSynchronize(domain as CFString)
        return CFPreferencesCopyAppValue($0 as CFString, domain as CFString)
    }
    var write: @Sendable (String, Any?) -> Void = {
        CFPreferencesSetAppValue($0 as CFString, $1 as CFPropertyList?, domain as CFString)
        CFPreferencesAppSynchronize(domain as CFString)
    }
    /// macOS starts it again at once.
    var restart: @Sendable () -> Void = {
        for dock in NSRunningApplication.runningApplications(withBundleIdentifier: domain) {
            kill(dock.processIdentifier, SIGTERM)
        }
    }

    static var usual: AppleDockSwitch {
        AppleDockSwitch(
            file: ConfigStore.defaultFile.deletingLastPathComponent().appending(path: "Dock/before.json"))
    }

    var isHidden: Bool { FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) }

    /// Who has to give it back: the number of a process, or that the next version will take it.
    private var owner: URL { file.deletingLastPathComponent().appending(path: "owner") }
    private static let next = "next"
    /// Seconds that the next version may take to start.
    static let longestHandover = 25.0

    private func setOwner(_ name: String) -> Bool {
        (try? Files.writePrivately(Data(name.utf8), to: owner)) != nil
    }
    private var ownerName: String? { try? String(contentsOf: owner, encoding: .utf8) }

    func handOver() { if isHidden { _ = setOwner(Self.next) } }

    private var now: AppleDockBefore {
        AppleDockBefore(hides: read(Self.hides) as? Bool, delay: read(Self.delay) as? Double)
    }
    private var saved: AppleDockBefore? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(AppleDockBefore.self, from: $0) }
    }

    /// - Parameter ours: the edge of our Dock, which Apple's has to leave.
    func hide(from ours: DockSide) -> Bool {
        let now = now
        let edge = read(Self.side) as? String
        let known = isHidden ? saved : nil
        var before = known ?? (now.isOurs ? AppleDockBefore(hides: nil, delay: nil) : now)
        if before.isMoved != true { before.side = edge }
        let place = AppleDockBefore.side(before: before.side, ours: ours)
        // When the file can't be read, nothing more is changed that couldn't be put back.
        let moves = (!isHidden || known != nil) && place != edge ?? DockSide.bottom.rawValue
        if moves { before.isMoved = true }
        if !isHidden || known != nil && known != before {
            // Without the way back it isn't hidden at all.
            guard let data = try? JSONEncoder().encode(before),
                (try? Files.writePrivately(data, to: file)) != nil
            else { return false }
        }
        guard setOwner(String(getpid())) else {
            giveBack()
            return false
        }
        guard !now.isOurs || moves else { return true }
        if moves { write(Self.side, place) }
        write(Self.delay, AppleDockBefore.hiddenDelay)
        write(Self.hides, true)
        restart()
        return true
    }

    /// Safe to call at any time, also twice.
    func giveBack() {
        guard isHidden else { return }
        let before = saved
        if before?.isMoved == true { write(Self.side, before?.side) }
        write(Self.delay, before?.delay)
        write(Self.hides, before?.hides)
        restart()
        for file in [file, owner] { try? FileManager.default.removeItem(at: file) }
    }

    // MARK: The guard

    func startGuard() -> Bool {
        let process = Process()
        process.executableURL = Bundle.main.executableURL
        process.arguments = [Self.argument, file.path(percentEncoded: false)]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return (try? process.run()) != nil
    }

    /// Ends when Snugbar ended, or when there is nothing left to give back.
    func guardParent() {
        setsid()
        // At logout macOS asks every program to end. The settings come first.
        signal(SIGTERM, SIG_IGN)
        signal(SIGHUP, SIG_IGN)
        // Whoever loses its parent gets number 1. So a number that macOS uses again can't fool us.
        let parent = getppid()
        wait(every: 0.5, for: parent) { getppid() != 1 }
    }

    /// - Parameter parent: whose settings are guarded. Another one in charge has a guard of its own.
    func wait(
        every seconds: Double, for parent: Int32 = getpid(), longest: Double = longestHandover,
        whileAlive isAlive: () -> Bool
    ) {
        var waited = 0.0
        while isHidden {
            if !isAlive() {
                // After an update the new version writes its own number. If it never does, the Mac gets its Dock back.
                let owner = ownerName
                if let id = owner.flatMap(Int32.init), id != parent, kill(id, 0) == 0 { return }
                guard owner == Self.next, waited < longest else { return giveBack() }
                waited += seconds
            }
            usleep(UInt32(seconds * 1_000_000))
        }
    }
}

@MainActor
final class AppleDock: AppleDocking {
    private let control: AppleDockSwitch
    private var hasGuard = false
    private var hiddenFrom: DockSide?

    init(control: AppleDockSwitch = .usual) { self.control = control }

    func items() -> [DockItem] {
        func list(_ key: String) -> [[String: Any]] { control.read(key) as? [[String: Any]] ?? [] }
        return DockItem.imported(apps: list("persistent-apps"), others: list("persistent-others"))
    }

    func hide(from side: DockSide) -> Bool {
        if hasGuard, hiddenFrom == side { return true }
        // The guard ends by itself when there is nothing to guard, so the file comes first.
        guard control.hide(from: side) else { return hasGuard }
        hiddenFrom = side
        guard !hasGuard else { return true }
        guard control.startGuard() else {
            control.giveBack()
            return false
        }
        hasGuard = true
        return true
    }

    func giveBack() {
        hasGuard = false
        control.giveBack()
    }

    func handOver() {
        guard hasGuard else { return giveBack() }
        hasGuard = false
        control.handOver()
    }

    func badges() async -> [String: String] {
        guard AXIsProcessTrusted(),
            let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return [:] }
        let id = dock.processIdentifier
        return await Task.detached(priority: .utility) { Self.readBadges(id) }.value
    }

    nonisolated private static func readBadges(_ id: pid_t) -> [String: String] {
        func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
        }
        let dock = AXUIElementCreateApplication(id)
        // A Dock that hangs must not hold us.
        AXUIElementSetMessagingTimeout(dock, 1)
        var found: [String: String] = [:]
        for list in value(dock, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            for item in value(list, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                guard let badge = value(item, "AXStatusLabel") as? String, !badge.isEmpty,
                    let url = value(item, kAXURLAttribute) as? URL
                else { continue }
                found[Files.plain(url)] = badge
            }
        }
        return found
    }
}

extension Files {
    /// A path without the stroke that folders get at the end.
    static func plain(_ url: URL) -> String {
        let path = url.path(percentEncoded: false)
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
