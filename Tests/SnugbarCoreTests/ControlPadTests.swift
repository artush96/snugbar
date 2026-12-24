import Foundation
import Testing

@testable import SnugbarCore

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
        layout.controls[.left].kind = .off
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

    private func decode(_ text: String) throws -> ControlPad {
        try JSONDecoder().decode(ControlPad.self, from: Data(text.utf8))
    }

    @Test func badValuesInAFileFallBack() throws {
        let pad = try decode(
            #"{"top":{"kind":"buttons","buttons":99},"left":"rocket","right":{"kind":"slider","slider":"off"}}"#
        )
        #expect(pad[.top] == EdgePart(.buttons, buttons: 4))
        #expect(pad[.left] == ControlPad()[.left])
        #expect(pad[.right].slider == .volume)
        #expect(pad[.bottom].kind == .off)
    }

    @Test func aPadFromVersionTwoKeepsItsSetup() throws {
        let pad = try decode(#"{"buttons":2,"left":"volume","right":"off"}"#)
        #expect(pad[.top] == EdgePart(.buttons, buttons: 2))
        #expect(pad.slider(on: .left) == .volume)
        #expect(pad[.right].kind == .off)
        #expect(pad[.bottom].kind == .off)
    }

    /// Every edge set to the same kind.
    private func full(_ kind: EdgePart.Kind, slider: EdgeSlider = .volume) -> PadLayout {
        var layout = layout
        for edge in PadEdge.allCases { layout.controls[edge] = EdgePart(kind, slider: slider, buttons: 4) }
        return layout
    }

    @Test func everyEdgeCanHaveButtonsWithTheirOwnZones() {
        guard case .controls(let shape) = full(.buttons).surface else { return }
        #expect(shape.part(x: 0.9, y: 0.95) == .button(3))
        #expect(shape.part(x: 0.1, y: 0.05) == .button(4))
        #expect(shape.part(x: 0.05, y: 0.75) == .button(8))
        #expect(shape.part(x: 0.05, y: 0.25) == .button(11))
        #expect(shape.part(x: 0.95, y: 0.55) == .button(13))
        #expect(shape.part(x: 0.5, y: 0.5) == .trackpad)
        #expect(shape.part(x: 0.16, y: 0.22) == .trackpad)
    }

    @Test func aPadWithEverythingOffIsAllTrackpad() {
        guard case .controls(let shape) = full(.off).surface else { return }
        for (x, y) in [(0.0, 0.0), (1, 1), (0, 1), (0.5, 0), (1, 0.5)] {
            #expect(shape.part(x: x, y: y) == .trackpad)
        }
    }

    @Test(arguments: [PadEdge.top, .bottom, .left, .right])
    func eachEdgeSlidesAlongItsOwnDirection(edge: PadEdge) {
        var pad = PadMachine(surface: full(.slider).surface)
        pad.press()
        let depth = edge == .top || edge == .right ? 0.97 : 0.03
        func at(_ place: Double, _ phase: Touch.Phase = .touching) -> [Touch] {
            [edge.isHorizontal ? touch(1, phase, x: place, y: depth) : touch(1, phase, x: depth, y: place)]
        }
        #expect(pad.touches(at(0.4, .began)) == nil)
        #expect(pad.touches(at(0.48)) == .slid(edge, steps: 1))
        #expect(pad.touches(at(0.59)) == .slid(edge, steps: 2))
        #expect(pad.touches(at(0.47)) == .slid(edge, steps: -2))
        #expect(pad.touches([]) == nil)
    }

    @Test func leavingAHorizontalSliderHandsThePointerBack() {
        var pad = PadMachine(surface: full(.slider).surface)
        pad.press()
        _ = pad.touches([touch(1, .began, x: 0.5, y: 0.05)])
        #expect(pad.touches([touch(x: 0.5, y: 0.2)]) == nil)
        #expect(!pad.isTracking)
    }

    @Test func mediaMovesInMuchSmallerSteps() {
        var pad = PadMachine(surface: full(.slider, slider: .media).surface)
        pad.press()
        _ = pad.touches([touch(1, .began, x: 0.4, y: 0.03)])
        _ = pad.touches([touch(x: 0.45, y: 0.03)])
        #expect(pad.touches([touch(x: 0.5012, y: 0.03)]) == .slid(.bottom, steps: 10))
    }

    @Test func zonesKnowTheirEdgeAndWidth() {
        var layout = full(.buttons)
        layout.setZone(4, Zone(width: 3))
        layout.setZone(8, Zone(width: 3))
        #expect(layout.edge(of: 13) == .right)
        #expect(layout.owner(of: 6) == 4)
        #expect(layout.columns(of: 4) == 3)
        #expect(layout.maxColumns(at: 6) == 2)
        #expect(layout.columns(of: 8) == 1)
        #expect(layout.maxColumns(at: 9) == 1)
        layout.controls[.bottom].kind = .slider
        #expect(layout.owner(of: 6) == 4)
        layout.controls[.right].buttons = 2
        #expect(layout.owner(of: 15) == 13)
        layout.style = .grid
        #expect(layout.edge(of: 13) == nil)
        #expect(layout.owner(of: 15) == 11)
    }

    @Test func copiesAndSharedFilesKeepTheStyle() throws {
        var layout = layout
        layout.controls[.top].buttons = 4
        #expect(layout.copy(named: "B").surface == layout.surface)
        let file = try JSONEncoder().encode(LayoutFile(exporting: [layout], home: "/Users/a"))
        #expect(try LayoutFile.read(file, home: "/Users/b")[0].surface == layout.surface)
    }

    /// A media slider at the bottom and one at the left, below buttons on top.
    private func mediaPad(skip: Int) -> PadMachine {
        var layout = layout
        layout.controls[.bottom] = EdgePart(.slider, slider: .media, skip: skip)
        layout.controls[.left] = EdgePart(.slider, slider: .media, skip: skip)
        var pad = PadMachine(surface: layout.surface)
        pad.press()
        return pad
    }

    private func tap(_ pad: inout PadMachine, x: Double, y: Double) -> PadMachine.Event? {
        _ = pad.touches([touch(1, .began, x: x, y: y)])
        return pad.touches([])
    }

    @Test func aTapAtTheEndsOfAMediaSliderSkips() {
        var pad = mediaPad(skip: 10)
        #expect(tap(&pad, x: 0.05, y: 0.05) == .skipped(.bottom, forward: false))
        #expect(tap(&pad, x: 0.95, y: 0.05) == .skipped(.bottom, forward: true))
        #expect(tap(&pad, x: 0.5, y: 0.05) == nil)
        // The left slider starts above the bottom one and ends below the buttons.
        #expect(tap(&pad, x: 0.03, y: 0.2) == .skipped(.left, forward: false))
        #expect(tap(&pad, x: 0.03, y: 0.75) == .skipped(.left, forward: true))
        #expect(tap(&pad, x: 0.03, y: 0.45) == nil)
    }

    @Test func withoutSkipButtonsATapDoesNothing() {
        var pad = mediaPad(skip: 0)
        #expect(tap(&pad, x: 0.05, y: 0.05) == nil)
    }

    @Test func slidingFromASkipButtonStillSlides() {
        var pad = mediaPad(skip: 5)
        _ = pad.touches([touch(1, .began, x: 0.05, y: 0.05)])
        #expect(pad.touches([touch(x: 0.1, y: 0.05)]) == .slid(.bottom, steps: 1))
        #expect(pad.touches([]) == nil)
    }

    @Test func aRestOrASecondFingerOnASkipButtonDoesNotSkip() {
        var pad = mediaPad(skip: 5)
        pad.allowsSwipes = false
        _ = pad.touches([touch(1, .began, x: 0.05, y: 0.05)], at: 0)
        #expect(pad.touches([], at: 1) == nil)
        _ = pad.touches([touch(1, .began, x: 0.05, y: 0.05)], at: 2)
        _ = pad.touches([touch(x: 0.05, y: 0.05), touch(2, .began, x: 0.5, y: 0.5)], at: 2.1)
        #expect(pad.touches([], at: 2.2) == nil)
    }

    @Test func skipButtonsBelongToMediaOnlyAndAreOffInOlderFiles() throws {
        #expect(EdgePart(.slider, slider: .media, skip: 7).skip == 0)
        let pad = try decode(
            #"{"bottom":{"kind":"slider","slider":"media"},"left":{"kind":"slider","slider":"volume","skip":5}}"#
        )
        #expect(pad.skip(on: .bottom) == 0)
        #expect(pad[.left].skip == 5)
        #expect(pad.skip(on: .left) == 0)
        var changed = pad
        changed[.bottom].skip = 10
        #expect(try JSONDecoder().decode(ControlPad.self, from: JSONEncoder().encode(changed)) == changed)
    }

    /// A finger at a place along an edge and this far in from it, both as shares.
    private func finger(_ edge: PadEdge, _ place: Double, depth: Double) -> [Touch] {
        let across = edge == .top || edge == .right ? 1 - depth : depth
        return [edge.isHorizontal ? touch(x: place, y: across) : touch(x: across, y: place)]
    }

    /// A pad with sliders everywhere and a finger that has just slid one step up.
    private func sliding(_ edge: PadEdge) -> PadMachine {
        var pad = PadMachine(surface: full(.slider).surface)
        pad.press()
        let start = finger(edge, 0.4, depth: 0.03)[0]
        _ = pad.touches([touch(1, .began, x: start.x, y: start.y)], at: 0)
        #expect(pad.touches(finger(edge, 0.48, depth: 0.03), at: 0.1) == .slid(edge, steps: 1))
        return pad
    }

    @Test(arguments: PadEdge.allCases)
    func holdingInTheMiddleCancelsASlide(edge: PadEdge) {
        var pad = sliding(edge)
        #expect(pad.touches(finger(edge, 0.6, depth: 0.5), at: 1) == .leftSlider(edge))
        #expect(pad.touches(finger(edge, 0.7, depth: 0.5), at: 1.5) == nil)
        #expect(pad.isTracking)
        #expect(pad.touches(finger(edge, 0.7, depth: 0.5), at: 1.61) == .cancelledSlide(edge))
        #expect(!pad.isTracking)
        #expect(pad.touches(finger(edge, 0.7, depth: 0.03), at: 1.7) == nil)
        #expect(pad.touches([], at: 1.8) == nil)
        #expect(pad.state == .armed)
    }

    @Test func comingBackInTimeGoesOnFromThere() {
        var pad = sliding(.left)
        _ = pad.touches(finger(.left, 0.6, depth: 0.5), at: 1)
        #expect(pad.touches(finger(.left, 0.8, depth: 0.03), at: 1.3) == .returnedToSlider(.left))
        #expect(pad.touches(finger(.left, 0.8, depth: 0.03), at: 3) == nil)
        #expect(pad.touches(finger(.left, 0.86, depth: 0.03), at: 3.1) == .slid(.left, steps: 1))
    }

    @Test func aCrookedSlideKeepsSliding() {
        var pad = sliding(.left)
        #expect(pad.touches(finger(.left, 0.59, depth: 0.14), at: 1) == .slid(.left, steps: 2))
    }

    @Test func liftingInTheMiddleBeforeTheHoldKeepsTheChange() {
        var pad = sliding(.bottom)
        _ = pad.touches(finger(.bottom, 0.5, depth: 0.6), at: 1)
        #expect(pad.touches([], at: 1.3) == nil)
        #expect(pad.state == .armed)
    }
}
