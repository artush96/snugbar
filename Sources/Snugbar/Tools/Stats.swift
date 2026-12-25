import AppKit
import Observation
import SnugbarCore

/// Numbers about the Mac in the menu bar. It reads them only while someone can see them or an alert needs them.
@MainActor
@Observable
final class Stats: Tool {
    private static let diskEvery: TimeInterval = 60
    /// Seconds between readings while the Mac runs on its battery.
    private static let slowest = 5

    private(set) var processor = History()
    private(set) var memory = History()
    private(set) var received = History()
    private(set) var sent = History()
    private(set) var free: Int64?
    private(set) var battery: Battery?
    private(set) var busiest: [BusyApp] = []
    /// While the cards are on the screen.
    var isOpen: Bool { viewers > 0 }
    /// Below the menu bar and in the window.
    private var viewers = 0
    /// While the Dock shows two of the numbers. It doesn't need the busiest programs, which cost more to find.
    private var isGlanced = false

    @ObservationIgnored let settings: ConfigStore
    @ObservationIgnored private let reader: any StatsReading
    @ObservationIgnored private let power: any PowerReading
    @ObservationIgnored private let readsFree: @Sendable () -> Int64?
    @ObservationIgnored private let say: ((StatsAlert) -> Void)?
    @ObservationIgnored private let message = MessagePanel()
    @ObservationIgnored private let showsItem: Bool
    @ObservationIgnored private var item: StatsItem?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var previous: StatsSample?
    @ObservationIgnored private var alerts = StatsAlertRules()
    @ObservationIgnored private var isDark = false
    @ObservationIgnored private var lastDisk = Date.distantPast
    @ObservationIgnored private var listeners: [any NSObjectProtocol] = []
    @ObservationIgnored var isSuspended = false

    /// - Parameter say: shows an alert. Tests replace it.
    init(
        settings: ConfigStore, reader: any StatsReading = StatsReader(),
        power: any PowerReading = PowerReader(),
        readsFree: @escaping @Sendable () -> Int64? = { Files.freeSpace },
        showsItem: Bool = true, say: ((StatsAlert) -> Void)? = nil
    ) {
        self.settings = settings
        self.reader = reader
        self.power = power
        self.readsFree = readsFree
        self.showsItem = showsItem
        self.say = say
        battery = power.battery
        power.listen { [weak self] in
            guard let self else { return }
            self.battery = power.battery
            self.follow()
        }
        let center = NSWorkspace.shared.notificationCenter
        for (name, isDark) in [
            (NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false),
        ] {
            listeners.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.isDark = isDark
                        self?.follow()
                    }
                })
        }
    }

    private var options: StatsSettings { settings.settings.stats }
    var isReading: Bool { timer != nil }

    func run(_ action: ToolAction) throws(ActionFailure) {}

    func settingsChanged() {
        if showsItem, !options.shown.isEmpty {
            if item == nil { item = StatsItem(stats: self) }
        } else {
            item?.remove()
            item = nil
        }
        follow()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        power.stop()
        for listener in listeners { NSWorkspace.shared.notificationCenter.removeObserver(listener) }
        listeners = []
        item?.remove()
        item = nil
        message.close()
    }

    func setOpen(_ isOpen: Bool) {
        let wasOpen = self.isOpen
        viewers = max(viewers + (isOpen ? 1 : -1), 0)
        guard self.isOpen != wasOpen else { return }
        busiest = []
        follow()
        if isOpen { look() }
    }

    func setGlanced(_ isGlanced: Bool) {
        guard self.isGlanced != isGlanced else { return }
        self.isGlanced = isGlanced
        follow()
    }

    /// Starts, slows down or ends the reading.
    private func follow() {
        let isNeeded = !isDark && (!options.shown.isEmpty || isOpen || isGlanced || options.hasAlerts)
        let isSaving = battery?.isPluggedIn == false && !isOpen
        let seconds = Double(isSaving ? max(options.interval, Self.slowest) : options.interval)
        guard isNeeded else {
            timer?.invalidate()
            timer = nil
            previous = nil
            alerts.pause()
            return
        }
        guard timer?.timeInterval != seconds else { return }
        timer?.invalidate()
        let timer = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        // macOS may join it with other work.
        timer.tolerance = seconds / 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        if previous == nil { look() }
    }

    /// Also called by tests, which can't wait for the time to pass.
    func look() {
        let sample = reader.sample()
        if let memory = sample.memory { self.memory.add(memory) }
        var load: Double?
        if let previous {
            load = previous.ticks.flatMap { sample.ticks?.load(since: $0) }
            if let load { processor.add(load) }
            let seconds = sample.date.timeIntervalSince(previous.date)
            if let speed = sample.network.speed(since: previous.network, seconds: seconds) {
                received.add(speed.received)
                sent.add(speed.sent)
            }
        }
        previous = sample
        if sample.date.timeIntervalSince(lastDisk) >= Self.diskEvery {
            lastDisk = sample.date
            Task { [weak self, readsFree] in
                let free = await Task.detached(priority: .utility) { readsFree() }.value
                self?.free = free
            }
        }
        for alert in alerts.update(
            load: load, free: free, battery: battery, settings: options, at: sample.date)
        {
            if let say {
                say(alert)
            } else {
                message.show(Strings.text(of: alert), symbol: "gauge.with.dots.needle.67percent", seconds: 6)
            }
        }
        if isOpen {
            Task { [weak self, reader] in
                let busiest = await reader.busiest()
                guard let self, self.isOpen, !busiest.isEmpty else { return }
                self.busiest = busiest
            }
        }
    }
}
