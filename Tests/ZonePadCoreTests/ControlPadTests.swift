import Foundation
import Testing

@testable import ZonePadCore

struct ControlPadTests {
    private let layout = PadLayout(name: "A", style: .controls)

    private func machine(swipes: Bool = false) -> PadMachine {
        var pad = PadMachine(surface: layout.surface)
        pad.allowsSwipes = swipes
        pad.press()
        return pad
    }

    private func touch(_ id: Int = 1, _ phase: Touch.Phase = .touching, x: Double, y: Double) -> Touch {
        Touch(id: id, phase: phase, x: x, y: y)
    }

    @Test func partsAreWhereTheyAreDrawn() {
        guard case .controls(let shape) = layout.surface else {
            Issue.record("Expected a control pad")
            return
        }
        #expect(shape.part(x: 0.1, y: 0.95) == .button(0))
        #expect(shape.part(x: 0.5, y: 0.95) == .button(1))
        #expect(shape.part(x: 1, y: 1) == .button(2))
        #expect(shape.part(x: 0.02, y: 0.5) == .slider(.left))
        #expect(shape.part(x: 0.98, y: 0) == .slider(.right))
        #expect(shape.part(x: 0.5, y: 0.5) == .trackpad)
        #expect(shape.part(x: .nan, y: .nan) == .trackpad)
    }

    @Test func aSideWithoutASliderIsTrackpad() {
        var layout = layout
        layout.controls.left = .off
        guard case .controls(let shape) = layout.surface else { return }
        #expect(shape.part(x: 0.02, y: 0.5) == .trackpad)
    }

    @Test func aTapOnAButtonRunsItWithoutTheKey() {
        var pad = machine()
        for _ in 0..<2 {
            #expect(pad.touches([touch(1, .began, x: 0.5, y: 0.9)]) == .entered(zone: 1))
            #expect(pad.isTracking)
            #expect(pad.touches([touch(1, .ended, x: 0.5, y: 0.9)]) == .fired(zone: 1))
        }
    }

    @Test func aFingerFromTheMiddleOwnsTheWholeTrackpadUntilItLifts() {
        var pad = machine()
        #expect(pad.touches([touch(1, .began, x: 0.5, y: 0.5)]) == nil)
        for (x, y) in [(0.5, 0.95), (0.98, 0.8), (0.98, 0.2), (0.02, 0.5)] {
            #expect(pad.touches([touch(x: x, y: y)]) == nil)
            #expect(!pad.isTracking)
        }
        #expect(pad.touches([touch(x: 0.02, y: 0.5), touch(2, .began, x: 0.5, y: 0.95)]) == nil)
        #expect(!pad.isTracking)
        #expect(pad.touches([]) == nil)
        #expect(pad.touches([touch(3, .began, x: 0.5, y: 0.95)]) == .entered(zone: 1))
    }

    @Test func movingAwayFromAButtonHandsThePointerBack() {
        var pad = machine()
        _ = pad.touches([touch(1, .began, x: 0.5, y: 0.9)])
        #expect(pad.touches([touch(x: 0.52, y: 0.88)]) == nil)
        #expect(pad.isTracking)
        #expect(pad.touches([touch(x: 0.5, y: 0.8)]) == nil)
        #expect(!pad.isTracking)
        #expect(pad.touches([]) == nil)
    }

    @Test func aSliderCountsStepsAndATapOnItDoesNothing() {
        var pad = machine()
        #expect(pad.touches([touch(1, .began, x: 0.97, y: 0.3)]) == nil)
        #expect(pad.isTracking)
        #expect(pad.touches([touch(x: 0.97, y: 0.38)]) == .slid(.right, steps: 1))
        #expect(pad.touches([touch(x: 0.97, y: 0.27)]) == .slid(.right, steps: -2))
        #expect(pad.touches([]) == nil)
        #expect(pad.touches([touch(2, .began, x: 0.97, y: 0.3)]) == nil)
        #expect(pad.touches([]) == nil)
        #expect(pad.state == .armed)
    }

    @Test func movingSidewaysOutOfASliderHandsThePointerBack() {
        var pad = machine()
        _ = pad.touches([touch(1, .began, x: 0.97, y: 0.3)])
        #expect(pad.touches([touch(x: 0.9, y: 0.3)]) == nil)
        #expect(!pad.isTracking)
    }

    @Test(arguments: [(0.5, 0.9), (0.97, 0.3)])
    func aRestingHandLetsGoOfThePointer(x: Double, y: Double) {
        var pad = machine()
        _ = pad.touches([touch(1, .began, x: x, y: y)], at: 10)
        pad.expire(at: 10.5)
        #expect(pad.isTracking)
        pad.expire(at: 11)
        #expect(!pad.isTracking)
        #expect(pad.touches([], at: 11.1) == nil)
        _ = pad.touches([touch(2, .began, x: x, y: y)], at: 20)
        #expect(pad.touches([touch(2, x: x, y: y)], at: 21) == nil)
        #expect(!pad.isTracking)
    }

    @Test func aSlideMayPause() {
        var pad = machine()
        _ = pad.touches([touch(1, .began, x: 0.97, y: 0.3)], at: 0)
        _ = pad.touches([touch(x: 0.97, y: 0.4)], at: 0.2)
        pad.expire(at: 9)
        #expect(pad.touches([touch(x: 0.97, y: 0.46)], at: 9) == .slid(.right, steps: 1))
    }

    @Test func touchesJustAfterTypingAreIgnored() {
        var pad = machine()
        pad.quietUntil = 5
        #expect(pad.touches([touch(1, .began, x: 0.5, y: 0.9)], at: 4.9) == nil)
        #expect(pad.touches([], at: 5.1) == nil)
        #expect(pad.touches([touch(2, .began, x: 0.5, y: 0.9)], at: 5.2) == .entered(zone: 1))
    }

    @Test func twoFingersScrollWhenAlwaysOnAndSwipeDuringAHold() {
        for swipes in [false, true] {
            var pad = machine(swipes: swipes)
            _ = pad.touches([touch(1, .began, x: 0.4, y: 0.5), touch(2, .began, x: 0.6, y: 0.5)])
            let event = pad.touches([touch(1, x: 0.2, y: 0.5), touch(2, x: 0.4, y: 0.5)])
            #expect(event == (swipes ? .swiped(.left) : nil))
        }
        var pad = machine()
        _ = pad.touches([touch(1, .began, x: 0.5, y: 0.9)])
        #expect(pad.touches([touch(1, x: 0.5, y: 0.9), touch(2, .began, x: 0.6, y: 0.9)]) == nil)
        #expect(!pad.isTracking)
        #expect(pad.touches([]) == nil)
    }

    @Test func aSilentTrackpadIsForgotten() {
        var pad = machine()
        _ = pad.touches([touch(1, .began, x: 0.5, y: 0.9)])
        pad.forgetTouches()
        #expect(pad.state == .armed)
        #expect(pad.touches([]) == nil)
    }

    @Test func onlyAControlPadCanBeAlwaysOn() throws {
        var config = try Configuration(layouts: [layout, PadLayout(name: "Grid")])
        #expect(config.alwaysOnLayout == nil)
        config.settings.alwaysOn = config.layouts[1].id
        #expect(config.alwaysOnLayout == nil)
        config.settings.alwaysOn = layout.id
        #expect(config.alwaysOnLayout?.id == layout.id)
        let saved = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(config))
        #expect(saved == config)
        config.delete(layout.id)
        #expect(config.alwaysOnLayout == nil)
    }

    @Test func badValuesInAFileFallBack() throws {
        let text = #"{"buttons":99,"left":"rocket","right":"off"}"#
        let pad = try JSONDecoder().decode(ControlPad.self, from: Data(text.utf8))
        #expect(pad.buttons == 3)
        #expect(pad.left == .brightness)
        #expect(pad.right == .off)
    }

    @Test func copiesAndSharedFilesKeepTheStyle() throws {
        var layout = layout
        layout.controls.buttons = 4
        #expect(layout.copy(named: "B").surface == layout.surface)
        let file = try JSONEncoder().encode(LayoutFile(exporting: [layout], home: "/Users/a"))
        #expect(try LayoutFile.read(file, home: "/Users/b")[0].surface == layout.surface)
    }
}
