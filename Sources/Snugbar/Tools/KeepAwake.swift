import AppKit
import Observation
import SnugbarCore

/// Asks macOS not to sleep, for as long as the user chose. Listens and counts only during that time.
@MainActor
@Observable
final class KeepAwake: Tool {
    private(set) var isAwake = false
    /// Nil while awake means until the user turns it off.
    private(set) var end: Date?
    /// Why it ended, when the user didn't do it.
    private(set) var stopped: AwakeStop?
    private(set) var isShortcutTaken = false

    @ObservationIgnored private let settings: ConfigStore
    @ObservationIgnored private let sleep: any SleepBlocking
    @ObservationIgnored private let power: any PowerReading
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let hotKey = HotKey()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var listeners: [(NotificationCenter, any NSObjectProtocol)] = []
    @ObservationIgnored private var heldScreen = false

    @ObservationIgnored var isSuspended = false {
        didSet { if isSuspended != oldValue { followShortcut() } }
    }

    init(
        settings: ConfigStore, sleep: any SleepBlocking = SleepBlocker(),
        power: any PowerReading = PowerReader(), now: @escaping () -> Date = { .now }
    ) {
        self.settings = settings
        self.sleep = sleep
        self.power = power
        self.now = now
        hotKey.onPress = { [weak self] in
            // Nobody sees a refusal otherwise.
            do { try self?.run(.toggleAwake) } catch { NSSound.beep() }
        }
    }

    private var options: AwakeSettings { settings.settings.awake }

    func run(_ action: ToolAction) throws(ActionFailure) {
        if isAwake { turnOff() } else { turnOn(for: options.length) }
        if let stopped { throw .awake(stopped) }
    }

    func turnOn(for length: AwakeLength) {
        turnOn(until: length.seconds.map { now().addingTimeInterval($0) })
    }

    /// - Parameter end: nil means until the user turns it off.
    func turnOn(until end: Date?) {
        self.end = end
        stopped = nil
        guard hold() else { return finish(.failed) }
        isAwake = true
        listen()
        check()
    }

    func turnOff() { finish(nil) }

    func stop() {
        turnOff()
        hotKey.stop()
    }

    func handOver(to next: inout Handover) {
        if isAwake { next.awake = Handover.Awake(end: end) }
        stop()
    }

    func settingsChanged() {
        followShortcut()
        guard isAwake else { return }
        if heldScreen != options.keepsScreenOn, !hold() { return finish(.failed) }
        check()
    }

    /// Ends when it is time to, otherwise waits for the end.
    private func check() {
        guard isAwake else { return }
        let reason = AwakeRules.stop(
            end: end, now: now(), battery: power.battery, limit: options.batteryLimit,
            isHot: ProcessInfo.processInfo.thermalState == .critical)
        if let reason { return finish(reason) }
        timer?.invalidate()
        timer = end.map { end in
            let timer = Timer(timeInterval: end.timeIntervalSince(now()), repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.check() }
            }
            timer.tolerance = 1
            RunLoop.main.add(timer, forMode: .common)
            return timer
        }
    }

    private func finish(_ reason: AwakeStop?) {
        sleep.release()
        power.stop()
        timer?.invalidate()
        timer = nil
        for (center, listener) in listeners { center.removeObserver(listener) }
        listeners = []
        isAwake = false
        end = nil
        stopped = reason
    }

    private func hold() -> Bool {
        heldScreen = options.keepsScreenOn
        return sleep.hold(keepsScreenOn: heldScreen, until: end)
    }

    private func listen() {
        guard listeners.isEmpty else { return }
        power.listen { [weak self] in self?.check() }
        // A timer stands still while the Mac sleeps, and doesn't know when the clock is changed.
        let events: [(NotificationCenter, Notification.Name)] = [
            (NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification),
            (.default, .NSSystemClockDidChange),
            (.default, ProcessInfo.thermalStateDidChangeNotification),
        ]
        listeners = events.map { center, name in
            let listener = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.check() }
            }
            return (center, listener)
        }
    }

    private func followShortcut() {
        isShortcutTaken = !hotKey.set(isSuspended ? nil : options.shortcut)
    }
}
