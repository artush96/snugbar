import Foundation
import Testing

@testable import SnugbarCore

struct ToolRulesTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let zoom = DeviceUser(device: .mic, app: "us.zoom.xos", name: "Zoom", isCertain: true)
    private let notes = DeviceUser(
        device: .mic, app: "com.apple.VoiceMemos", name: "Voice Memos", isCertain: true)

    @Test func holdingGivesTheOtherStateForAMoment() {
        var state = MicState()
        state.hold()
        #expect(state.isMuted)
        state.release()
        #expect(!state.isMuted)
        state.toggle()
        #expect(state.isMuted)
        state.hold()
        #expect(!state.isMuted)
        // Toggled while held: the choice counts after the key is let go.
        state.toggle()
        state.release()
        #expect(!state.isMuted)
        state.hold()
        state.adopt(false)
        state.release()
        #expect(!state.isMuted)
    }

    @Test func twoAppsAtOnceAreTwoUses() {
        var log = UseLog()
        #expect(log.update([zoom], at: start, isAway: false).map(\.isNew) == [true])
        #expect(log.update([zoom, notes], at: start + 10, isAway: true).map(\.use.user) == [notes])
        #expect(log.running.count == 2)
        #expect(log.uses[0].wasAway)
        #expect(log.update([notes], at: start + 60, isAway: false).isEmpty)
        #expect(log.uses[1].end == start + 60)
        #expect(log.uses[0].end == nil)
        // The clock went back.
        _ = log.update([], at: start - 100, isAway: false)
        #expect(log.uses[0].end == log.uses[0].start)
    }

    @Test func aShortGapIsTheSameUse() {
        var log = UseLog()
        _ = log.update([zoom], at: start, isAway: false)
        _ = log.update([], at: start + 5, isAway: false)
        #expect(log.update([zoom], at: start + 6, isAway: false).isEmpty)
        #expect(log.uses.count == 1)
        _ = log.update([], at: start + 7, isAway: false)
        let later = log.update([zoom], at: start + 20, isAway: false)
        #expect(later.map(\.isNew) == [false])
        #expect(log.uses.count == 2)
    }

    @Test func theLogStaysSmallAndForgets() throws {
        var log = UseLog()
        for index in 0..<(UseLog.capacity + 20) {
            _ = log.update([zoom], at: start + Double(index * 10), isAway: false)
            _ = log.update([], at: start + Double(index * 10 + 5), isAway: false)
        }
        #expect(log.uses.count == UseLog.capacity)
        _ = log.update([notes], at: start + 90_000, isAway: false)
        log.trim(days: 1, now: start + 86_400 * 3)
        // What still runs stays, however old.
        #expect(log.uses.map(\.user) == [notes])
        let saved = try JSONDecoder().decode(UseLog.self, from: JSONEncoder().encode(log))
        #expect(saved.uses == log.uses)
        #expect(saved.running.isEmpty)
        _ = log.update([], at: start + 90_001, isAway: false)
        log.clear()
        #expect(log.uses.isEmpty)
    }

    @Test func theWheelTurnsAround() {
        var settings = MouseSettings()
        let turn = WheelAmount(lines: 3, points: 30, fixed: 2.5)
        #expect(
            WheelRules.change(turn, isSideways: false, settings: settings)
                == WheelAmount(lines: -3, points: -30, fixed: -2.5))
        settings.reversesSideways = false
        #expect(WheelRules.change(turn, isSideways: true, settings: settings) == turn)
        settings.lines = 2
        #expect(
            WheelRules.change(turn, isSideways: false, settings: settings)
                == WheelAmount(lines: -2, points: -20, fixed: -2))
        // A slow turn is less than a line for macOS.
        settings.reverses = false
        #expect(
            WheelRules.change(
                WheelAmount(lines: 0, points: -1, fixed: -0.1), isSideways: false, settings: settings)
                == WheelAmount(lines: -2, points: -20, fixed: -2))
        let nothing = WheelAmount(lines: 0, points: 0, fixed: 0)
        #expect(WheelRules.change(nothing, isSideways: false, settings: settings) == nothing)
    }

    @Test func aTakenPressTakesItsReleaseAlong() {
        var buttons = MouseButtons()
        #expect(buttons.down(3, use: .back) == .run(.back))
        #expect(buttons.dragged(3) == .swallow)
        #expect(buttons.dragged(2) == .pass)
        #expect(buttons.up(3) == .swallow)
        #expect(buttons.up(3) == .pass)
        #expect(buttons.down(2, use: .asMac) == .pass)
        #expect(buttons.up(2) == .pass)
        let settings = MouseSettings()
        #expect([0, 1, 2, 3, 4, 5].map(settings.use) == [.asMac, .asMac, .asMac, .back, .forward, .asMac])
    }

    @Test func damagedToolSettingsFallBack() throws {
        let json = """
            {"mic":{"isOn":true,"shortcut":{"keyCode":0,"modifiers":0}},"watch":{"maxAge":-1,"tell":"x"},
             "mirror":{"closesAfter":-5,"size":"huge"},"mouse":{"lines":1000,"fourth":"launch"}}
            """
        let read = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        var mic = MicSettings()
        mic.isOn = true
        #expect(read.mic == mic)
        #expect(read.watch == WatchSettings())
        #expect(read.mirror == MirrorSettings())
        #expect(read.mouse == MouseSettings())
        #expect(ToolID.allCases.filter(read.isOn) == [.micMute])
        #expect(!ToolID.allCases.contains(where: AppSettings().isOn))
    }
}
