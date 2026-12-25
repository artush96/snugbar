import AppKit
import Carbon.HIToolbox
import SnugbarCore
import Testing

@testable import Snugbar

@MainActor
@Suite(.serialized)
struct MoreToolTests {
    private let store = ConfigStore(
        file: FileManager.default.temporaryDirectory.appending(path: "snugbar-tools-\(UUID())/config.json"))

    private func wait(until done: () -> Bool) async {
        for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    // MARK: Mic mute

    @Test func everyMicrophoneIsMutedAndGivenBack() throws {
        let microphones = FakeMicrophones()
        microphones.all += [
            Microphone(id: "usb", isDefault: false, isMuted: false, volume: 0.7),
            Microphone(id: "muted before", isDefault: false, isMuted: true, volume: nil),
        ]
        let defaults = temporaryDefaults()
        var said: [String] = []
        let mic = MicMute(settings: store, microphones: microphones, defaults: defaults) { said.append($0) }
        #expect(!mic.isMuted)
        try mic.run(.toggleMic)
        #expect(mic.isMuted)
        #expect(microphones.all.allSatisfy { $0.isMuted == true })
        mic.stop()
        #expect(microphones.all.map(\.isMuted) == [false, false, true])
        #expect(microphones.volumes["usb"] == .some(0.7))
        #expect(microphones.onChange == nil)
        #expect(said == [Strings.micMuted])
    }

    @Test func aNewMicrophoneIsMutedToo() {
        let microphones = FakeMicrophones()
        let mic = MicMute(
            settings: store, microphones: microphones, defaults: temporaryDefaults(), say: { _ in })
        mic.toggle()
        microphones.all.append(Microphone(id: "AirPods", isDefault: false, isMuted: false, volume: 0.4))
        microphones.onChange?()
        #expect(mic.isMuted)
        #expect(microphones.all.allSatisfy { $0.isMuted == true })
        mic.toggle()
        #expect(microphones.volumes["AirPods"] == .some(0.4))
        mic.stop()
    }

    @Test func aChangeElsewhereChangesOurSign() {
        let microphones = FakeMicrophones()
        let mic = MicMute(
            settings: store, microphones: microphones, defaults: temporaryDefaults(), say: { _ in })
        mic.toggle()
        microphones.set("built-in", isMuted: false, volume: nil)
        microphones.onChange?()
        #expect(!mic.isMuted)
        microphones.set("built-in", isMuted: true, volume: nil)
        microphones.onChange?()
        #expect(mic.isMuted)
        mic.stop()
    }

    @Test func aMicrophoneWithoutMuteIsNeverCalledMuted() {
        let microphones = FakeMicrophones()
        microphones.all = [Microphone(id: "odd", isDefault: true, isMuted: nil, volume: nil)]
        let mic = MicMute(
            settings: store, microphones: microphones, defaults: temporaryDefaults(), say: { _ in })
        #expect(throws: ActionFailure.micRefused) { try mic.run(.toggleMic) }
        #expect(!mic.isMuted)
        mic.stop()
    }

    @Test func theNextStartGivesBackAfterACrash() {
        let microphones = FakeMicrophones()
        microphones.all = [Microphone(id: "usb", isDefault: true, isMuted: false, volume: 0.3)]
        let defaults = temporaryDefaults()
        let crashed = MicMute(settings: store, microphones: microphones, defaults: defaults, say: { _ in })
        crashed.toggle()
        #expect(microphones.all[0].isMuted == true)
        let next = MicMute(settings: store, microphones: microphones, defaults: defaults, say: { _ in })
        #expect(microphones.all[0].isMuted == false)
        #expect(microphones.volumes["usb"] == .some(0.3))
        #expect(!next.isMuted)
        next.stop()
    }

    // MARK: Watch

    private let zoom = DeviceUser(device: .mic, app: "us.zoom.xos", name: "Zoom", isCertain: true)

    private func makeWatch(
        _ finder: FakeUsers, _ file: URL, isOwn: Bool = false, say: @escaping (String) -> Void
    )
        -> DeviceWatch
    {
        DeviceWatch(
            settings: store, finder: finder, file: file, isOwnCamera: { isOwn }, isAway: { false }, say: say)
    }

    private func newFile() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "snugbar-watch-\(UUID())/uses.json")
    }

    @Test func usesAreSavedToldAndForgotten() throws {
        let finder = FakeUsers()
        let file = newFile()
        var said: [String] = []
        let watch = makeWatch(finder, file) { said.append($0) }
        finder.users = [zoom]
        finder.onChange?()
        finder.onChange?()
        #expect(said == [Strings.uses(zoom)])
        #expect(watch.current.count == 1)
        let path = file.path(percentEncoded: false)
        let rights = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
        #expect(rights == 0o600)
        watch.stop()
        #expect(watch.log.uses[0].end != nil)
        let again = makeWatch(finder, file) { said.append($0) }
        #expect(again.log.uses.count == 1)
        again.stop()
        again.forget()
        #expect(!FileManager.default.fileExists(atPath: path))
    }

    @Test func theCameraKeepsItsFirstGuessAndSkipsOurMirror() {
        let finder = FakeUsers()
        func camera(_ name: String) -> DeviceUser {
            DeviceUser(device: .camera, app: name, name: name, isCertain: false)
        }
        let watch = makeWatch(finder, newFile()) { _ in }
        finder.users = [camera("FaceTime")]
        finder.onChange?()
        finder.users = [camera("Notes")]
        finder.onChange?()
        #expect(watch.log.uses.map(\.user.name) == ["FaceTime"])
        #expect(Strings.name(of: watch.log.uses[0].user) == "Probably FaceTime")
        watch.stop()
        let own = makeWatch(finder, newFile(), isOwn: true) { _ in }
        finder.onChange?()
        #expect(own.log.uses.isEmpty)
        own.stop()
    }

    @Test func helpersCountAsTheirApp() {
        let helper =
            "/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Chrome Helper.app"
        #expect(DeviceUsers.outermostApp(of: helper)?.lastPathComponent == "Google Chrome.app")
        #expect(DeviceUsers.outermostApp(of: "/usr/libexec/corespeechd") == nil)
    }

    // MARK: Mirror

    @Test func theCameraIsOnOnlyWhileTheMirrorIsOpen() async throws {
        let camera = FakeCamera()
        let mirror = Mirror(settings: store, camera: camera, showsWindow: false)
        #expect(!camera.isOn)
        try mirror.run(.toggleMirror)
        await wait { mirror.state == .running }
        #expect(camera.isOn)
        #expect(camera.isMirrored)
        store.edit { $0.settings.mirror.isMirrored = false }
        mirror.settingsChanged()
        await wait { !camera.isMirrored }
        #expect(camera.starts == 2)
        store.edit { $0.settings.mirror.size = .large }
        mirror.settingsChanged()
        #expect(camera.starts == 2)
        mirror.toggle()
        #expect(!mirror.isOpen)
        #expect(!camera.isOn)
        #expect(camera.onChange == nil)
        mirror.stop()
    }

    @Test func theMirrorTellsWhyItIsDark() async {
        let camera = FakeCamera()
        camera.access = .notAsked
        camera.answer = .refused
        let mirror = Mirror(settings: store, camera: camera, showsWindow: false)
        mirror.open()
        #expect(!mirror.isOpen)
        await wait { mirror.isOpen }
        #expect(mirror.state == .refused)
        #expect(camera.starts == 0)
        mirror.close()
        camera.access = .allowed
        camera.works = false
        mirror.open()
        await wait { mirror.state == .noCamera }
        #expect(mirror.state == .noCamera)
        camera.works = true
        camera.onChange?()
        await wait { mirror.state == .running }
        #expect(mirror.state == .running)
        mirror.stop()
    }

    // MARK: Mouse

    private final class Runner: ActionRunning {
        var actions: [ZoneAction] = []
        func run(_ action: ZoneAction) async throws(ActionFailure) { actions.append(action) }
    }

    @Test func theTapExistsOnlyWithAMouse() async {
        let mice = FakeMice()
        mice.isConnected = false
        let tap = FakeTap()
        let runner = Runner()
        let mouse = Mouse(settings: store, devices: mice, tap: tap, runner: runner)
        mouse.settingsChanged()
        #expect(tap.decide == nil)
        #expect(mouse.state == .noMouse)
        mice.isConnected = true
        mice.onChange?()
        #expect(mouse.state == .working)
        let turn = WheelAmount(lines: 1, points: 10, fixed: 1)
        let still = WheelAmount(lines: 0, points: 0, fixed: 0)
        #expect(
            tap.decide?(.wheel(down: turn, sideways: still))
                == .scroll(down: WheelAmount(lines: -1, points: -10, fixed: -1), sideways: still))
        #expect(tap.decide?(.other) == .pass)
        #expect(tap.decide?(.down(3)) == .swallow)
        await wait { !runner.actions.isEmpty }
        #expect(runner.actions == [MouseButtonUse.back.action])
        // The exception starts between press and release: both still belong together.
        store.edit { $0.settings.mouse.exclude(LinkedApp(bundleID: "game", name: "Game")) }
        mouse.frontApp = "game"
        #expect(tap.decide?(.up(3)) == .swallow)
        #expect(tap.decide?(.down(3)) == .pass)
        #expect(tap.decide?(.wheel(down: turn, sideways: still)) == .pass)
        mice.isConnected = false
        mice.onChange?()
        #expect(tap.decide == nil)
        mice.isConnected = true
        tap.isAllowed = false
        mice.onChange?()
        #expect(mouse.state == .refused)
        // The permission was given.
        tap.isAllowed = true
        mouse.settingsChanged()
        #expect(mouse.state == .working)
        mouse.stop()
        #expect(tap.decide == nil)
        #expect(mice.onChange == nil)
    }

    @Test func realEventsAreReadAndChanged() throws {
        let event = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: 3, wheel2: 0, wheel3: 0))
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
        event.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
        guard case .wheel(let down, _) = MouseEvent(.scrollWheel, event) else {
            Issue.record("Not seen as a wheel")
            return
        }
        #expect(down.lines == 3)
        let next = WheelRules.change(down, isSideways: false, settings: MouseSettings())
        event.setWheel(next, isSideways: false)
        #expect(event.wheel(isSideways: false) == next)
        #expect(event.wheel(isSideways: true).lines == 0)
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        #expect(MouseEvent(.scrollWheel, event) == .other)
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
        event.setIntegerValueField(.eventSourceUnixProcessID, value: 77)
        #expect(MouseEvent(.scrollWheel, event) == .other)
        #expect(!MouseDevices.isMouse(name: "Magic Trackpad", isBuiltIn: false))
        #expect(!MouseDevices.isMouse(name: "Apple Internal Keyboard / Trackpad", isBuiltIn: true))
        #expect(MouseDevices.isMouse(name: "USB Receiver", isBuiltIn: false))
    }

    // MARK: All of them

    private struct WeakTool {
        weak var tool: (any Tool)?
    }

    /// The real listeners, which only read. The microphone is never muted and the camera never started.
    @Test func onAndOffAHundredTimesLeavesNothing() async {
        await CountingTurn.take()
        defer { CountingTurn.give() }
        let relays = Relays.count
        let file = newFile()
        let host = ToolHost(
            settings: store,
            make: { id, settings in
                switch id {
                case .keepAwake: KeepAwake(settings: settings)
                case .micMute: MicMute(settings: settings, defaults: temporaryDefaults(), say: { _ in })
                case .watch: DeviceWatch(settings: settings, file: file, say: { _ in })
                case .mirror: Mirror(settings: settings, showsWindow: false)
                case .mouse: Mouse(settings: settings, tap: FakeTap())
                // These have their own test.
                default: fatalError("Not turned on here")
                }
            })
        func turn(_ isOn: Bool) {
            store.edit {
                $0.settings.mic.isOn = isOn
                $0.settings.watch.isOn = isOn
                $0.settings.mirror.isOn = isOn
                $0.settings.mouse.isOn = isOn
            }
        }
        host.start()
        var ports = Self.ports()
        var quietRounds = 0
        for _ in 0..<100 {
            turn(true)
            await wait { host.tools.count == 4 }
            let held = host.tools.values.map { WeakTool(tool: $0) }
            turn(false)
            await wait { host.tools.isEmpty }
            #expect(held.count == 4)
            #expect(held.allSatisfy { $0.tool == nil })
            let now = Self.ports()
            if now <= ports { quietRounds += 1 }
            ports = now
        }
        #expect(Relays.count == relays)
        // A leak would add something in every round. Other tests and loading frameworks add only in some.
        #expect(quietRounds > 30)
        host.stop()
    }

    /// The connections of this process to the system.
    /// Apple's own function for this left one port behind each time.
    @Test func theBatteryReaderLeavesNoPorts() async {
        await CountingTurn.take()
        defer { CountingTurn.give() }
        let reader = PowerReader()
        reader.listen {}
        reader.stop()
        let before = Self.ports()
        for _ in 0..<500 {
            reader.listen {}
            reader.stop()
        }
        // Other tests may open some at the same time.
        #expect(Self.ports() < before + 250)
    }

    private static func ports() -> Int {
        var names: mach_port_name_array_t?
        var types: mach_port_type_array_t?
        var nameCount: mach_msg_type_number_t = 0
        var typeCount: mach_msg_type_number_t = 0
        guard mach_port_names(mach_task_self_, &names, &nameCount, &types, &typeCount) == KERN_SUCCESS else {
            return -1
        }
        for (address, count) in [(UInt(bitPattern: names), nameCount), (UInt(bitPattern: types), typeCount)] {
            vm_deallocate(mach_task_self_, vm_address_t(address), vm_size_t(count) * 4)
        }
        return Int(nameCount)
    }

    @Test func aToolIsInTheMenuOrHasItsOwnIcon() async {
        store.edit {
            $0.settings.mirror.isOn = true
            $0.settings.mic.isOn = true
            $0.settings.cleaner.isOn = true
            $0.settings.watch.isOn = true
        }
        let tools = ToolHost.standIns(settings: store)
        tools.start()
        func titles() -> [String] {
            ToolID.allCases.filter { !store.settings.ownIcons.contains($0) }
                .flatMap { ToolMenu.items(for: $0, tools) }.map(\.title)
        }
        #expect(titles().contains(Strings.mirror) && titles().contains(Strings.watchHistory + "…"))
        #expect(ToolIcons.shown(store.settings, tools).isEmpty)
        store.edit { $0.settings.ownIcons = [.mirror, .cleaner, .keys] }
        #expect(!titles().contains(Strings.mirror) && !titles().contains(Strings.cleaner + "…"))
        // Show keys is off, so it has no icon.
        #expect(Set(ToolIcons.shown(store.settings, tools).keys) == [.mirror, .cleaner])
        // Mic mute has one only while muted.
        tools.micMute?.toggle()
        #expect(ToolIcons.shown(store.settings, tools)[.micMute] != nil)
        store.edit { $0.settings.mic.showsSign = false }
        #expect(ToolIcons.shown(store.settings, tools)[.micMute] == nil)
        tools.micMute?.toggle()
        tools.stop()
    }

    @Test func theHistoryIsSortedByDay() throws {
        let zone = try #require(TimeZone(identifier: "UTC"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let mic = DeviceUser(device: .mic, app: "a", name: "A", isCertain: true)
        let camera = DeviceUser(device: .camera, app: "b", name: "B", isCertain: false)
        var log = UseLog()
        let noon = Date(timeIntervalSince1970: 43_200)
        for (user, hours) in [(mic, 0.0), (camera, 1), (mic, 24), (camera, 48)] {
            let time = noon.addingTimeInterval(hours * 3600)
            _ = log.update([user], at: time, isAway: false)
            _ = log.update([], at: time.addingTimeInterval(60), isAway: false)
        }
        let all = WatchHistoryView.days(log.uses, of: nil, calendar: calendar)
        #expect(all.map(\.uses.count) == [1, 1, 2])
        #expect(all.map(\.id) == all.map(\.id).sorted(by: >))
        #expect(WatchHistoryView.days(log.uses, of: .camera, calendar: calendar).map(\.uses.count) == [1, 1])
        #expect(WatchHistoryView.days([], of: nil).isEmpty)
    }

    // MARK: The tools in the history window

    @Test func theToolsTakeThePlaceOfTheList() async throws {
        let tools = ToolHost(settings: store)
        let picker = ToolPicker(store: store, tools: tools)
        let model = HistoryModel(
            store: ClipStore(
                file: FileManager.default.temporaryDirectory.appending(path: "snugbar-none-\(UUID()).sqlite"))
        )
        var commands: [HistoryModel.Command] = []
        model.onCommand = { commands.append($0) }
        // Without the tools there is nothing to switch to.
        model.toggleTools()
        #expect(!model.showsTools)
        model.picker = picker
        model.toggleTools()
        #expect(model.showsTools && picker.found.isEmpty && picker.selected == nil)
        model.openSettings()
        // Escape first clears the words, then goes back to the list, and only then closes the window.
        picker.query = "a"
        model.cancel()
        #expect(picker.query.isEmpty && model.showsTools)
        model.cancel()
        #expect(!model.showsTools)
        model.openSettings()
        model.cancel()
        #expect(commands == [.openAllTools, .openSettings, .close])
        model.toggleTools()
        model.reset()
        #expect(!model.showsTools)
    }

    @Test func theArrowsMoveThroughTheTools() {
        store.edit { configuration in
            configuration.settings.awake.isOn = true
            configuration.settings.keys.isOn = true
            configuration.settings.uninstaller.isOn = true
            configuration.settings.cleaner.isOn = true
            configuration.settings.background.isOn = true
            configuration.settings.mirror.isOn = true
        }
        let tools = ToolHost(settings: store, make: { _, _ in FakeTool() })
        tools.start()
        defer { tools.stop() }
        let picker = ToolPicker(store: store, tools: tools)
        let all: [ToolID] = [.keepAwake, .mirror, .keys, .uninstaller, .cleaner, .background]
        #expect(picker.found == all)
        #expect(picker.selected == .keepAwake)
        picker.move(by: -1)
        #expect(picker.selected == .keepAwake)
        picker.move(by: 1)
        picker.move(by: ToolPicker.columns)
        #expect(picker.selected == .background)
        // There is no row below the last one.
        picker.move(by: ToolPicker.columns)
        picker.move(by: -ToolPicker.columns)
        #expect(picker.selected == .keepAwake)
        picker.query = "unin"
        #expect(picker.found == [.uninstaller] && picker.selected == .uninstaller)
        picker.look = .list
        #expect(store.settings.toolLook == .list)
    }

    @Test func timeLeftIsRoundedUp() {
        let now = Date(timeIntervalSince1970: 0)
        #expect(Strings.timeLeft(from: now, to: now.addingTimeInterval(84 * 60)) == "1 h 24 min left")
        #expect(Strings.timeLeft(from: now, to: now.addingTimeInterval(120 * 60)) == "2 h left")
        #expect(Strings.timeLeft(from: now, to: now.addingTimeInterval(61)) == "2 min left")
        #expect(Strings.timeLeft(from: now, to: now) == "1 min left")
    }

    @Test func theMenuOfTheAppHasTheUsualShortcuts() {
        var isShown = false
        let menu = MainMenu.make { isShown = true }
        let keys = menu.items.compactMap(\.submenu).flatMap(\.items).map(\.keyEquivalent)
        for key in [",", "q", "c", "v", "x", "a", "z", "w"] { #expect(keys.contains(key)) }
        menu.items[0].submenu?.performActionForItem(at: 0)
        #expect(isShown)
    }
}
