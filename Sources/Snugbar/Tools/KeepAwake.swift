import AppKit
import Observation
import SnugbarCore

/// Asks macOS not to sleep, for as long as the user chose or while a rule fits. Without either it listens to nothing.
@MainActor
@Observable
final class KeepAwake: Tool {
    /// What the user started by hand.
    struct Session: Equatable {
        /// Nil means no end by the clock.
        var end: Date?
        /// Until this app quits.
        var app: LinkedApp?
        /// Until this download is over.
        var file: URL?
    }

    private struct Hold: Equatable {
        var screen: Bool
        var end: Date?
    }

    private(set) var isAwake = false
    private(set) var session: Session?
    /// The rule that fits, when the user started nothing.
    private(set) var rule: AwakeRule?
    /// The user turned it off while a rule fitted. Rules wait until none fits any more.
    private(set) var isPaused = false
    /// Why it ended, when the user didn't do it.
    private(set) var stopped: AwakeStop?
    private(set) var isShortcutTaken = false
    /// Whether closing the lid is safe for the work now.
    private(set) var isLidHeld = false
    private(set) var lidStatus = LidStatus.off
    var end: Date? { session?.end }

    @ObservationIgnored private let settings: ConfigStore
    @ObservationIgnored private let sleep: any SleepBlocking
    @ObservationIgnored private let power: any PowerReading
    @ObservationIgnored private let watcher: any AwakeWatching
    @ObservationIgnored private let lid: any LidHolding
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let play: (Bool) -> Void
    @ObservationIgnored private let hotKey = HotKey()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var listeners: [(NotificationCenter, any NSObjectProtocol)] = []
    @ObservationIgnored private var watched: Set<AwakeRule.Kind>?
    @ObservationIgnored private var held: Hold?
    @ObservationIgnored private var isLocked = false
    @ObservationIgnored private var meter = LoadMeter()
    @ObservationIgnored private var lastTicks: (ticks: ProcessorTicks, time: Date)?
    @ObservationIgnored private var download: DownloadWatch?
    @ObservationIgnored private var usesLid = false
    /// Away from a desk. Nil while it is open.
    @ObservationIgnored private var closedSince: Date?
    @ObservationIgnored private var lastRenewal: Date?

    @ObservationIgnored var isSuspended = false {
        didSet { if isSuspended != oldValue { followShortcut() } }
    }

    init(
        settings: ConfigStore, sleep: any SleepBlocking = SleepBlocker(),
        power: any PowerReading = PowerReader(), watcher: any AwakeWatching = AwakeWatcher(),
        lid: any LidHolding = LidHelper(),
        now: @escaping () -> Date = { .now }, play: @escaping (Bool) -> Void = KeepAwake.sound
    ) {
        self.settings = settings
        self.sleep = sleep
        self.power = power
        self.watcher = watcher
        self.lid = lid
        self.now = now
        self.play = play
        hotKey.onPress = { [weak self] in
            // Nobody sees a refusal otherwise.
            do { try self?.run(.toggleAwake) } catch { NSSound.beep() }
        }
    }

    nonisolated static func sound(isStart: Bool) {
        NSSound(named: isStart ? "Pop" : "Bottle")?.play()
    }

    private var options: AwakeSettings { settings.settings.awake }
    private var rules: [AwakeRule] { options.rules.filter(\.isOn) }

    func run(_ action: ToolAction) throws(ActionFailure) {
        if isAwake { return turnOff() }
        turnOn(for: options.length)
        if !isAwake, let stopped { throw .awake(stopped) }
    }

    func turnOn(for length: AwakeLength) {
        turnOn(until: length.seconds.map { now().addingTimeInterval($0) })
    }

    /// - Parameter end: nil means until the user turns it off.
    func turnOn(until end: Date?) { begin(Session(end: end)) }

    func turnOn(whileOpen app: LinkedApp) { begin(Session(app: app)) }

    func turnOn(untilDownloaded file: URL) { begin(Session(file: file)) }

    func extend(by seconds: TimeInterval) {
        guard let end else { return }
        session?.end = end.addingTimeInterval(seconds)
        check()
    }

    private func begin(_ next: Session) {
        session = next
        stopped = nil
        isPaused = false
        download = next.file.flatMap(watcher.mark).map { DownloadWatch($0, now: now()) }
        check()
    }

    func turnOff() {
        // Otherwise a rule would turn it on again at once.
        isPaused = isPaused || fitting() != nil
        session = nil
        stopped = nil
        check()
    }

    func startAtLaunch() { if options.startsAtLaunch { turnOn(for: .untilOff) } }

    func stop() {
        session = nil
        rule = nil
        stopped = nil
        isPaused = false
        rest()
        isAwake = false
        hotKey.stop()
    }

    func forget() { if usesLid { lid.unregister() } }

    func handOver(to next: inout Handover) {
        next.awake = session.map { Handover.Awake(end: $0.end, app: $0.app, file: $0.file) }
        next.isAwakePaused = isPaused
        stop()
    }

    func goOn(_ received: Handover) {
        if let left = received.awake {
            begin(Session(end: left.end, app: left.app, file: left.file))
        } else if received.isAwakePaused == true {
            isPaused = true
            check()
        }
    }

    func settingsChanged() {
        followShortcut()
        if options.worksWithLidClosed != usesLid {
            usesLid = options.worksWithLidClosed
            if usesLid { lid.register() } else { lid.unregister() }
        }
        lookAtLidStatus()
        check()
    }

    var hasLid: Bool { lid.isClosed != nil }

    /// Again after the user was in System Settings.
    func lookAtLidStatus() {
        let next = usesLid ? lid.status : .off
        guard next != lidStatus else { return }
        lidStatus = next
        check()
    }

    /// Looks at everything again: whether to be awake, and what to wait for.
    private func check() {
        guard session != nil || !rules.isEmpty else {
            isPaused = false
            rule = nil
            return apply()
        }
        listen()
        measure()
        let battery = power.battery
        let isHot = ProcessInfo.processInfo.thermalState == .critical
        func reason(_ end: Date?) -> AwakeStop? {
            AwakeRules.stop(
                end: end, now: now(), battery: battery, limit: options.batteryLimit, isHot: isHot)
        }
        if let session, let reason = reason(session.end) ?? (isOver(session) ? .done : nil) {
            self.session = nil
            stopped = reason
        }
        let fitting = fitting()
        if fitting == nil, isPaused { isPaused = false }
        let isBlocked = reason(nil)
        // Written only when they are different: whatever shows them is drawn again each time.
        let next = session == nil && !isPaused && isBlocked == nil ? fitting : nil
        if rule != next { rule = next }
        if next != nil, stopped != nil { stopped = nil }
        if fitting != nil, !isPaused, session == nil, let isBlocked, stopped != isBlocked {
            stopped = isBlocked
        }
        apply()
    }

    private func fitting() -> AwakeRule? {
        let rules = rules
        guard !rules.isEmpty else { return nil }
        var facts = watcher.facts(for: Set(rules.map(\.kind)))
        facts.isPluggedIn = power.battery?.isPluggedIn ?? true
        return rules.first { $0.fits(facts, isBusy: meter.isBusy(above: $0.load), now: now()) }
    }

    private func isOver(_ session: Session) -> Bool {
        if let app = session.app { return !watcher.facts(for: [.app]).running.contains(app.bundleID) }
        guard let file = session.file else { return false }
        return download?.isOver(watcher.mark(of: file), now: now()) ?? true
    }

    /// One reading of the processor for each step, however often something else happens.
    private func measure() {
        guard rules.contains(where: { $0.kind == .processor }) else {
            meter = LoadMeter()
            lastTicks = nil
            return
        }
        let time = now()
        if let lastTicks, abs(time.timeIntervalSince(lastTicks.time)) < LoadMeter.step - 1 { return }
        guard let ticks = watcher.ticks() else { return }
        if let load = lastTicks.flatMap({ ticks.load(since: $0.ticks) }) { meter.add(load) }
        lastTicks = (ticks, time)
    }

    private func followLid(isWanted: Bool) {
        guard usesLid, isWanted, let isClosed = lid.isClosed else { return letLidGo() }
        let battery = power.battery
        let isAtDesk =
            battery?.isPluggedIn != false && watcher.facts(for: [.screen]).hasOtherScreen
        if !isClosed || isAtDesk {
            closedSince = nil
        } else if closedSince == nil {
            closedSince = now()
            if isLidHeld { lid.darken() }
        }
        let thermal = ProcessInfo.processInfo.thermalState
        guard lidStatus == .ready,
            LidRules.mayHold(
                closedFor: closedSince.map { now().timeIntervalSince($0) }, hours: options.lidHours,
                battery: battery, limit: options.batteryLimit,
                isWarm: thermal == .serious || thermal == .critical)
        else { return giveSleepBack() }
        if let lastRenewal, abs(now().timeIntervalSince(lastRenewal)) < LidRules.renewal { return }
        lastRenewal = now()
        lid.hold(isAtDesk: isAtDesk) { [weak self] isHeld in
            guard let self, lastRenewal != nil else { return }
            if isLidHeld != isHeld { isLidHeld = isHeld }
            // Asked again at the next look.
            if !isHeld { lastRenewal = nil }
        }
    }

    private func giveSleepBack() {
        if lastRenewal != nil || isLidHeld { lid.release() }
        lastRenewal = nil
        if isLidHeld { isLidHeld = false }
    }

    private func letLidGo() {
        giveSleepBack()
        closedSince = nil
    }

    private func apply() {
        let wasAwake = isAwake
        followLid(isWanted: session != nil || rule != nil)
        if session != nil || rule != nil {
            let next = Hold(
                screen: options.keepsScreenOn && !(options.darkWhenLocked && isLocked) && closedSince == nil,
                end: session?.end)
            if next == held || sleep.hold(keepsScreenOn: next.screen, until: next.end) {
                held = next
            } else {
                held = nil
                session = nil
                rule = nil
                stopped = .failed
            }
        } else if held != nil {
            sleep.release()
            held = nil
        }
        if session?.file == nil { download = nil }
        let isAwakeNow = held != nil
        if isAwake != isAwakeNow { isAwake = isAwakeNow }
        if session == nil, rules.isEmpty { rest() } else { wait() }
        if isAwake != wasAwake, options.playsSound { play(isAwake) }
    }

    private func wait() {
        timer?.invalidate()
        var times = rules.compactMap { $0.nextChange(after: now()) }
        if let end = session?.end { times.append(end) }
        if session?.file != nil { times.append(now().addingTimeInterval(DownloadWatch.step)) }
        if rules.contains(where: { $0.kind == .processor }) {
            times.append(now().addingTimeInterval(LoadMeter.step))
        }
        if usesLid, session != nil || rule != nil { times.append(now().addingTimeInterval(LidRules.step)) }
        timer = times.min().map { next in
            let timer = Timer(timeInterval: max(next.timeIntervalSince(now()), 0), repeats: false) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.check() }
            }
            timer.tolerance = 1
            RunLoop.main.add(timer, forMode: .common)
            return timer
        }
    }

    /// Gives back everything but the shortcut.
    private func rest() {
        if held != nil { sleep.release() }
        held = nil
        letLidGo()
        power.stop()
        watcher.stop()
        watched = nil
        timer?.invalidate()
        timer = nil
        for (center, listener) in listeners { center.removeObserver(listener) }
        listeners = []
        meter = LoadMeter()
        lastTicks = nil
        download = nil
    }

    private func listen() {
        var kinds = Set(rules.map(\.kind))
        if session?.app != nil { kinds.insert(.app) }
        if kinds != watched {
            watched = kinds
            watcher.listen(to: kinds) { [weak self] in self?.check() }
        }
        guard listeners.isEmpty else { return }
        isLocked = watcher.isLocked
        power.listen { [weak self] in self?.check() }
        let workspace = NSWorkspace.shared.notificationCenter
        let system = DistributedNotificationCenter.default()
        // A timer stands still while the Mac sleeps, and doesn't know when the clock is changed.
        on(workspace, NSWorkspace.didWakeNotification) { $0.check() }
        on(.default, .NSSystemClockDidChange) { $0.check() }
        on(.default, ProcessInfo.thermalStateDidChangeNotification) { $0.check() }
        on(workspace, NSWorkspace.willSleepNotification) { $0.fallsAsleep() }
        on(system, Notification.Name("com.apple.screenIsLocked")) { $0.setLocked(true) }
        on(system, Notification.Name("com.apple.screenIsUnlocked")) { $0.setLocked(false) }
    }

    private func on(
        _ center: NotificationCenter, _ name: Notification.Name,
        _ act: @escaping @MainActor @Sendable (KeepAwake) -> Void
    ) {
        let listener = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { act(self) } }
        }
        listeners.append((center, listener))
    }

    private func fallsAsleep() {
        guard options.endsWithSleep, session != nil else { return }
        session = nil
        stopped = .done
        check()
    }

    private func setLocked(_ isLocked: Bool) {
        self.isLocked = isLocked
        check()
    }

    private func followShortcut() {
        isShortcutTaken = !hotKey.set(isSuspended ? nil : options.shortcut)
    }
}
