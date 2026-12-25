import AppKit
import Carbon.HIToolbox
import IOKit.pwr_mgt
import SnugbarCore
import Testing

@testable import Snugbar

@MainActor
@Suite(.serialized)
struct ToolTests {
    private final class Sleep: SleepBlocking {
        var held: (screen: Bool, end: Date?)?
        var refuses = false
        func hold(keepsScreenOn: Bool, until end: Date?) -> Bool {
            held = refuses ? nil : (keepsScreenOn, end)
            return !refuses
        }
        func release() { held = nil }
    }

    private final class Power: PowerReading {
        var battery: Battery? = Battery(percent: 80, isPluggedIn: false)
        var onChange: (@MainActor () -> Void)?
        func listen(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
        func stop() { onChange = nil }
    }

    private final class Clock { var now = Date(timeIntervalSince1970: 1_800_000_000) }

    private let store = ConfigStore(
        file: FileManager.default.temporaryDirectory.appending(path: "snugbar-tools-\(UUID())/config.json"))
    private let sleep = Sleep()
    private let power = Power()
    private let clock = Clock()

    private func makeAwake() -> KeepAwake {
        KeepAwake(settings: store, sleep: sleep, power: power, now: { [clock] in clock.now })
    }

    private func wait(until done: () -> Bool) async {
        for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func oneActionTurnsItOnAndOff() throws {
        let awake = makeAwake()
        try awake.run(.toggleAwake)
        #expect(awake.isAwake)
        #expect(sleep.held?.screen == true)
        #expect(sleep.held?.end == clock.now.addingTimeInterval(3600))
        try awake.run(.toggleAwake)
        #expect(!awake.isAwake)
        #expect(sleep.held == nil)
        #expect(power.onChange == nil)
        #expect(awake.stopped == nil)
    }

    @Test func itEndsAfterTheMacSleptPastTheTime() {
        let awake = makeAwake()
        awake.turnOn(for: .hour1)
        clock.now += 3599
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        #expect(awake.isAwake)
        clock.now += 7200
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        #expect(!awake.isAwake)
        #expect(awake.stopped == .done)
        #expect(sleep.held == nil)
    }

    @Test func itEndsByItselfWithARealTimer() async {
        let awake = KeepAwake(settings: store, sleep: sleep, power: power)
        awake.turnOn(until: .now.addingTimeInterval(0.1))
        #expect(awake.isAwake)
        try? await Task.sleep(for: .milliseconds(100))
        await wait { !awake.isAwake }
        #expect(awake.stopped == .done)
    }

    @Test func aLowBatteryEndsAndRefusesIt() {
        let awake = makeAwake()
        awake.turnOn(for: .untilOff)
        power.battery = Battery(percent: 10, isPluggedIn: false)
        power.onChange?()
        #expect(awake.stopped == .battery)
        #expect(sleep.held == nil)
        #expect(throws: ActionFailure.awake(.battery)) { try awake.run(.toggleAwake) }
        #expect(!awake.isAwake)
        power.battery = Battery(percent: 10, isPluggedIn: true)
        #expect(throws: Never.self) { try awake.run(.toggleAwake) }
        #expect(awake.isAwake)
        awake.stop()
    }

    @Test func aRefusalByMacOSIsShown() {
        sleep.refuses = true
        let awake = makeAwake()
        #expect(throws: ActionFailure.awake(.failed)) { try awake.run(.toggleAwake) }
        #expect(!awake.isAwake)
    }

    @Test func settingsCountAtOnce() {
        let awake = makeAwake()
        awake.turnOn(for: .hour1)
        store.edit { $0.settings.awake.keepsScreenOn = false }
        awake.settingsChanged()
        #expect(sleep.held?.screen == false)
        #expect(sleep.held?.end == clock.now.addingTimeInterval(3600))
        power.battery = Battery(percent: 25, isPluggedIn: false)
        store.edit { $0.settings.awake.batteryLimit = 30 }
        awake.settingsChanged()
        #expect(awake.stopped == .battery)
    }

    @Test func aToolExistsOnlyWhileItsSwitchIsOn() async {
        let host = ToolHost(settings: store)
        host.start()
        #expect(host.tools.isEmpty)
        #expect(throws: ActionFailure.toolOff) { try host.run(.toggleAwake) }
        store.edit { $0.settings.awake.isOn = true }
        await wait { host.awake != nil }
        #expect(host.awake != nil)
        store.edit { $0.settings.awake.isOn = false }
        await wait { host.awake == nil }
        #expect(host.tools.isEmpty)
        host.stop()
        store.edit { $0.settings.awake.isOn = true }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(host.tools.isEmpty)
    }

    /// The real thing, without stand-ins.
    @Test func onAndOffAHundredTimesLeavesNothing() async throws {
        let host = ToolHost(settings: store)
        let shortcut = Shortcut(keyCode: UInt16(kVK_F18), modifiers: [.command, .shift, .option, .control])
        store.edit {
            $0.settings.awake.shortcut = shortcut
            $0.settings.awake.batteryLimit = AwakeSettings.noLimit
        }
        host.start()
        let before = heldNow()
        for _ in 0..<100 {
            store.edit { $0.settings.awake.isOn = true }
            await wait { host.awake != nil }
            weak var tool: KeepAwake?
            tool = host.awake
            #expect(tool != nil)
            try host.run(.toggleAwake)
            #expect(heldNow() == before + 1)
            store.edit { $0.settings.awake.isOn = false }
            await wait { host.awake == nil }
            #expect(tool == nil)
        }
        #expect(heldNow() == before)
        // The shortcut is free again.
        let other = HotKey()
        #expect(other.set(shortcut))
        other.stop()
        host.stop()
    }

    /// How many times this process keeps the Mac awake, as macOS counts it.
    private func heldNow() -> Int {
        var all: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&all) == kIOReturnSuccess,
            let list = all?.takeRetainedValue() as? [NSNumber: [[String: Any]]]
        else { return -1 }
        return (list[NSNumber(value: getpid())] ?? [])
            .filter { ($0[kIOPMAssertionNameKey] as? String)?.contains(Strings.keepAwake) == true }.count
    }

    @Test func eachShortcutRunsOnlyItsOwn() throws {
        var pressed: [String] = []
        let keys = ["first", "second"].map { name in
            let key = HotKey()
            key.onPress = { pressed.append(name) }
            return key
        }
        for (key, code) in zip(keys, [kVK_F17, kVK_F16]) {
            #expect(
                key.set(Shortcut(keyCode: UInt16(code), modifiers: [.command, .shift, .option, .control])))
        }
        for key in keys { try send(key) }
        #expect(pressed == ["first", "second"])
        for key in keys { key.stop() }
    }

    /// What macOS sends when the shortcut is pressed.
    private func send(_ key: HotKey) throws {
        var event: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
        let made = try #require(event)
        var id = key.id
        SetEventParameter(
            made, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
            MemoryLayout<EventHotKeyID>.size, &id)
        SendEventToEventTarget(made, GetApplicationEventTarget())
        ReleaseEvent(made)
    }

    @Test func theMenuOffersEveryLength() async throws {
        store.edit { $0.settings.awake.isOn = true }
        let host = ToolHost(settings: store, make: { _, _ in makeAwake() })
        host.start()
        let history = HistoryController(
            settings: store,
            store: ClipStore(
                file: FileManager.default.temporaryDirectory.appending(path: "snugbar-\(UUID())/h.sqlite")),
            runner: ActionRunner(), pasteboard: .withUniqueName(),
            screenshots: ScreenshotWatcher { FileManager.default.temporaryDirectory })
        let item = StatusItem(
            model: PadModel(store: store), history: history, tools: host,
            actions: StatusItem.Actions(
                setPadEnabled: { _ in }, allowAccess: {}, retry: {}, openSettings: {}))
        func menu(_ title: String) -> NSMenu? { item.makeMenu().items.first { $0.title == title }?.submenu }
        let lengths = AwakeLength.allCases.map(\.title)
        let offered = try #require(menu(Strings.keepAwake))
        #expect(offered.items.prefix(lengths.count).map(\.title) == lengths)
        offered.performActionForItem(at: lengths.count - 1)
        let running = try #require(menu(Strings.awake(until: nil)))
        running.performActionForItem(at: 0)
        #expect(host.awake?.isAwake == false)
        #expect(menu(Strings.keepAwake) != nil)
        host.stop()
        history.stop()
    }

    @Test func theSidebarShowsPagesOfToolsThatAreOn() {
        var settings = AppSettings()
        let group = SettingsPane.Group.tools
        #expect(group.panes(for: settings, showing: .general) == [.tools])
        #expect(group.panes(for: settings, showing: .keepAwake) == [.tools, .keepAwake])
        settings.awake.isOn = true
        #expect(group.panes(for: settings, showing: .general) == [.tools, .keepAwake])
        for tool in ToolID.allCases { #expect(SettingsPane(tool).tool == tool) }
        let plain = StatusItem.image("rectangle.grid.3x2", hasSign: false)
        let signed = StatusItem.image("rectangle.grid.3x2", hasSign: true)
        #expect(signed?.isTemplate == true)
        #expect(signed?.size == plain?.size)
        #expect(signed?.tiffRepresentation != plain?.tiffRepresentation)
    }
}
