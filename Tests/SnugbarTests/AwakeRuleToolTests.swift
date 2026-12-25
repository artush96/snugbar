import AppKit
import SnugbarCore
import Testing

@testable import Snugbar

@MainActor
@Suite(.serialized)
struct AwakeRuleToolTests {
    private final class Sleep: SleepBlocking {
        var held: (screen: Bool, end: Date?)?
        var count = 0
        func hold(keepsScreenOn: Bool, until end: Date?) -> Bool {
            held = (keepsScreenOn, end)
            count += 1
            return true
        }
        func release() { held = nil }
    }

    private final class Watcher: AwakeWatching {
        var known = AwakeFacts()
        var load: ProcessorTicks?
        var file: DownloadMark?
        var isLocked = false
        var kinds: Set<AwakeRule.Kind>?
        var onChange: (@MainActor () -> Void)?
        func facts(for kinds: Set<AwakeRule.Kind>) -> AwakeFacts { known }
        func ticks() -> ProcessorTicks? { load }
        func mark(of file: URL) -> DownloadMark? { self.file }
        func listen(to kinds: Set<AwakeRule.Kind>, _ onChange: @escaping @MainActor () -> Void) {
            self.kinds = kinds
            self.onChange = onChange
        }
        func stop() {
            kinds = nil
            onChange = nil
        }
    }

    private final class Lid: LidHolding {
        var isClosed: Bool? = false
        var status = LidStatus.off
        var holds: [Bool] = []
        var isHeld = false
        var darkened = 0
        func register() { status = .needsApproval }
        func unregister() {
            release()
            status = .off
        }
        func hold(isAtDesk: Bool, _ answer: @escaping @MainActor (Bool) -> Void) {
            holds.append(isAtDesk)
            isHeld = true
            answer(true)
        }
        func release() { isHeld = false }
        func darken() { darkened += 1 }
    }

    private final class Clock { var now = Date(timeIntervalSince1970: 1_800_000_000) }
    private final class Sounds { var played: [Bool] = [] }

    private let store = ConfigStore(
        file: FileManager.default.temporaryDirectory.appending(path: "snugbar-awake-\(UUID())/config.json"))
    private let sleep = Sleep()
    private let power = FakePower()
    private let watcher = Watcher()
    private let lid = Lid()
    private let clock = Clock()
    private let sounds = Sounds()
    private let app = LinkedApp(bundleID: "a.b", name: "B")

    private func make(_ rules: AwakeRule...) -> KeepAwake {
        store.edit { $0.settings.awake.rules = rules }
        let awake = KeepAwake(
            settings: store, sleep: sleep, power: power, watcher: watcher, lid: lid,
            now: { [clock] in clock.now },
            play: { [sounds] in sounds.played.append($0) })
        awake.settingsChanged()
        return awake
    }

    @Test func aRuleStartsAndEndsItAndItListensOnlyToWhatItNeeds() {
        let awake = make(AwakeRule(.app, app: app))
        #expect(!awake.isAwake && watcher.kinds == [.app])
        watcher.known.running = ["a.b"]
        watcher.onChange?()
        #expect(awake.isAwake && awake.rule?.app == app && sleep.held != nil && awake.end == nil)
        watcher.onChange?()
        #expect(sleep.count == 1)
        watcher.known.running = []
        watcher.onChange?()
        #expect(!awake.isAwake && sleep.held == nil)
        store.edit { $0.settings.awake.rules = [] }
        awake.settingsChanged()
        #expect(watcher.kinds == nil && power.onChange == nil)
        awake.stop()
    }

    @Test func turningItOffHoldsUntilNoRuleFits() throws {
        watcher.known.hasOtherScreen = true
        let awake = make(AwakeRule(.screen))
        #expect(awake.isAwake)
        try awake.run(.toggleAwake)
        #expect(!awake.isAwake && awake.isPaused)
        watcher.onChange?()
        #expect(!awake.isAwake)
        watcher.known.hasOtherScreen = false
        watcher.onChange?()
        #expect(!awake.isPaused)
        watcher.known.hasOtherScreen = true
        watcher.onChange?()
        #expect(awake.isAwake)
        awake.stop()
        #expect(sleep.held == nil && watcher.kinds == nil)
    }

    @Test func aRuleGoesOnAfterTheTimeIsOver() {
        watcher.known.hasOtherScreen = true
        let awake = make(AwakeRule(.screen))
        awake.turnOn(for: .hour1)
        #expect(sleep.held?.end == clock.now + 3600)
        clock.now += 3600
        watcher.onChange?()
        #expect(awake.isAwake && awake.session == nil && awake.rule != nil)
        #expect(sleep.held != nil && sleep.held?.end == nil)
        awake.stop()
    }

    @Test func aLowBatteryStopsARuleUntilTheChargerComes() {
        watcher.known.hasOtherScreen = true
        let awake = make(AwakeRule(.screen))
        power.battery = Battery(percent: 5, isPluggedIn: false)
        power.onChange?()
        #expect(!awake.isAwake && awake.stopped == .battery && sleep.held == nil)
        power.battery = Battery(percent: 5, isPluggedIn: true)
        power.onChange?()
        #expect(awake.isAwake && awake.stopped == nil)
        awake.stop()
    }

    @Test func aBusyProcessorKeepsItAwake() {
        watcher.load = ProcessorTicks(busy: [0], idle: 0)
        let awake = make(AwakeRule(.processor))
        for step in 1...6 {
            #expect(!awake.isAwake)
            clock.now += LoadMeter.step
            watcher.load = ProcessorTicks(busy: [UInt32(step * 90)], idle: UInt32(step * 10))
            watcher.onChange?()
            // Something else that happens in between is not another reading.
            watcher.onChange?()
        }
        #expect(awake.isAwake)
        awake.stop()
    }

    @Test func itEndsWithTheAppOrTheDownload() {
        let awake = make()
        watcher.known.running = ["a.b"]
        awake.turnOn(whileOpen: app)
        #expect(awake.isAwake && Strings.awake(awake).contains("B"))
        watcher.known.running = []
        watcher.onChange?()
        #expect(!awake.isAwake && awake.stopped == .done)
        #expect(watcher.kinds == nil)

        watcher.file = DownloadMark(size: 1, changed: nil)
        awake.turnOn(untilDownloaded: URL(filePath: "/tmp/film.part"))
        #expect(awake.isAwake)
        watcher.file = nil
        power.onChange?()
        #expect(!awake.isAwake && awake.stopped == .done)
        awake.turnOn(untilDownloaded: URL(filePath: "/tmp/gone.part"))
        #expect(!awake.isAwake)
    }

    @Test func theLidMayCloseOnlyAfterTheYesAndForALimitedTime() {
        let awake = make()
        #expect(lid.status == .off)
        store.edit {
            $0.settings.awake.worksWithLidClosed = true
            $0.settings.awake.lidHours = 1
        }
        awake.settingsChanged()
        #expect(awake.lidStatus == .needsApproval)
        awake.turnOn(for: .hours5)
        #expect(!lid.isHeld && !awake.isLidHeld)
        lid.status = .ready
        awake.lookAtLidStatus()
        #expect(lid.isHeld && awake.isLidHeld && lid.holds == [false])
        clock.now += 30
        power.onChange?()
        #expect(lid.holds.count == 1)
        clock.now += 30
        lid.isClosed = true
        power.onChange?()
        #expect(lid.holds.count == 2 && lid.darkened == 1 && sleep.held?.screen == false)
        clock.now += 3599
        power.onChange?()
        #expect(lid.isHeld)
        clock.now += 1
        power.onChange?()
        #expect(!lid.isHeld && !awake.isLidHeld && awake.isAwake)
        // Open again: it starts from the beginning.
        lid.isClosed = false
        power.onChange?()
        #expect(lid.isHeld && sleep.held?.screen == true)
        // At a desk a closed lid is normal.
        lid.isClosed = true
        watcher.known.hasOtherScreen = true
        clock.now += 7200
        power.onChange?()
        #expect(lid.isHeld && lid.holds.last == true && lid.darkened == 1)
        awake.turnOff()
        #expect(!lid.isHeld)
        awake.stop()
        awake.forget()
        #expect(lid.status == .off)
    }

    @Test func aLowBatteryLetsTheClosedMacSleepEvenWithoutALimit() {
        store.edit {
            $0.settings.awake.worksWithLidClosed = true
            $0.settings.awake.batteryLimit = AwakeSettings.noLimit
        }
        let awake = make()
        lid.status = .ready
        awake.lookAtLidStatus()
        awake.turnOn(for: .untilOff)
        #expect(lid.isHeld)
        power.battery = Battery(percent: 9, isPluggedIn: false)
        power.onChange?()
        #expect(!lid.isHeld && awake.isAwake)
        store.edit { $0.settings.awake.worksWithLidClosed = false }
        awake.settingsChanged()
        #expect(lid.status == .off)
        awake.stop()
    }

    @Test func itCanBeMadeLonger() {
        let awake = make()
        awake.turnOn(for: .hour1)
        awake.extend(by: 900)
        #expect(sleep.held?.end == clock.now + 4500)
        awake.turnOn(for: .untilOff)
        awake.extend(by: 900)
        #expect(awake.isAwake && awake.end == nil)
        awake.stop()
    }

    @Test func theSmallerChoicesWork() {
        store.edit {
            $0.settings.awake.darkWhenLocked = true
            $0.settings.awake.endsWithSleep = true
            $0.settings.awake.playsSound = true
        }
        let awake = make()
        awake.startAtLaunch()
        #expect(!awake.isAwake)
        store.edit { $0.settings.awake.startsAtLaunch = true }
        watcher.isLocked = true
        awake.startAtLaunch()
        #expect(awake.isAwake && sleep.held?.screen == false)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
        #expect(!awake.isAwake)
        #expect(sounds.played == [true, false])
    }

    @Test func anUpdateKeepsWhatWasGoingOn() {
        watcher.known.running = ["a.b"]
        let first = make()
        first.turnOn(whileOpen: app)
        var next = Handover()
        first.handOver(to: &next)
        #expect(sleep.held == nil)
        let second = make()
        second.goOn(next)
        #expect(second.session?.app == app && second.isAwake)
        second.stop()
        let third = make(AwakeRule(.app, app: app))
        third.turnOff()
        var paused = Handover()
        third.handOver(to: &paused)
        let fourth = make(AwakeRule(.app, app: app))
        fourth.goOn(paused)
        #expect(fourth.isPaused && !fourth.isAwake)
        fourth.stop()
    }

    /// The real thing, only reading.
    @Test func theRealWatcherSeesThisMac() async throws {
        let watcher = AwakeWatcher()
        let facts = watcher.facts(for: Set(AwakeRule.Kind.allCases))
        #expect(!facts.running.isEmpty)
        #expect(watcher.ticks() != nil)
        let folder = FileManager.default.temporaryDirectory.appending(path: "snugbar-\(UUID()).download")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let part = folder.appending(path: "part")
        try Data(count: 10).write(to: part)
        #expect(watcher.mark(of: folder)?.size == 10)
        try Data(count: 25).write(to: part)
        #expect(watcher.mark(of: folder)?.size == 25)
        try FileManager.default.removeItem(at: folder)
        #expect(watcher.mark(of: folder) == nil)
        weak var weakWatcher: AwakeWatcher?
        for _ in 0..<100 {
            let watcher = AwakeWatcher()
            watcher.listen(to: Set(AwakeRule.Kind.allCases)) {}
            watcher.stop()
            weakWatcher = watcher
        }
        #expect(weakWatcher == nil)
    }
}
