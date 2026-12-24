import Testing

@testable import ZonePadCore

struct PadMachineTests {
    private func machine(held: Bool = true) -> PadMachine {
        var machine = PadMachine(surface: .grid(PadShape(grid: .large)))
        if held { machine.press() }
        return machine
    }

    private func touch(_ id: Int, _ phase: Touch.Phase, x: Double = 0.1, y: Double = 0.9) -> Touch {
        Touch(id: id, phase: phase, x: x, y: y)
    }

    @Test func tapFiresOnLift() {
        var pad = machine()
        #expect(pad.touches([touch(1, .hovering)]) == nil)
        #expect(pad.touches([touch(1, .began)]) == .entered(zone: 0))
        #expect(pad.isTracking)
        #expect(pad.touches([touch(1, .touching)]) == nil)
        #expect(pad.touches([touch(1, .ended)]) == .fired(zone: 0))
        #expect(pad.state == .armed)
    }

    @Test func fastTapWithoutABeganFrameStillFires() {
        var pad = machine()
        _ = pad.touches([touch(1, .hovering)])
        #expect(pad.touches([touch(1, .touching)]) == .entered(zone: 0))
        #expect(pad.touches([]) == .fired(zone: 0))
    }

    @Test func slidingFiresTheLastZoneOnly() {
        var pad = machine()
        _ = pad.touches([touch(1, .began)])
        #expect(pad.touches([touch(1, .touching, x: 0.6)]) == .entered(zone: 2))
        #expect(pad.touches([touch(1, .ended, x: 0.1)]) == .fired(zone: 2))
    }

    @Test func severalTapsInOneHold() {
        var pad = machine()
        for _ in 0..<3 {
            #expect(pad.touches([touch(1, .began)]) == .entered(zone: 0))
            #expect(pad.touches([touch(1, .ended)]) == .fired(zone: 0))
        }
    }

    @Test func nothingHappensWithoutTheKey() {
        var pad = machine(held: false)
        #expect(pad.touches([touch(1, .began)]) == nil)
        #expect(pad.touches([touch(1, .ended)]) == nil)
        #expect(pad.state == .idle)
    }

    @Test func releasingTheKeyMidTouchAbandonsTheChoice() {
        var pad = machine()
        _ = pad.touches([touch(1, .began)])
        pad.release()
        #expect(pad.touches([touch(1, .ended)]) == nil)
        #expect(pad.state == .idle)
    }

    @Test func aFingerAlreadyRestingIsIgnoredAndDoesNotBlock() {
        var pad = machine()
        #expect(pad.touches([touch(9, .touching)]) == nil)
        #expect(pad.state == .armed)
        #expect(pad.touches([touch(9, .touching), touch(1, .began)]) == .entered(zone: 0))
        #expect(pad.touches([touch(9, .touching), touch(1, .ended)]) == .fired(zone: 0))
        #expect(pad.touches([touch(9, .ended)]) == nil)
    }

    @Test func twoFingersNeverFireAZone() {
        var pad = machine()
        _ = pad.touches([touch(1, .began)])
        #expect(pad.touches([touch(1, .touching), touch(2, .began)]) == nil)
        #expect(!pad.isTracking)
        #expect(pad.touches([touch(1, .ended), touch(2, .touching)]) == nil)
        #expect(pad.state == .yielded)
        #expect(pad.touches([]) == nil)
        #expect(pad.state == .armed)
    }

    @Test func liftingBothFingersWithoutMovingDoesNothing() {
        var pad = machine()
        #expect(pad.touches([touch(1, .began), touch(2, .began)]) == nil)
        #expect(pad.touches([]) == nil)
        #expect(pad.state == .armed)
    }

    @Test func threeFingersYield() {
        var pad = machine()
        #expect(pad.touches([touch(1, .began), touch(2, .began), touch(3, .began)]) == nil)
        #expect(pad.state == .yielded)
    }

    @Test func swappingFingersInOneFrameDoesNotFire() {
        var pad = machine()
        _ = pad.touches([touch(1, .began)])
        #expect(pad.touches([touch(1, .ended), touch(2, .began)]) == nil)
        #expect(pad.state == .yielded)
    }

    private func pair(_ phase: Touch.Phase, x: Double, y: Double) -> [Touch] {
        [touch(1, phase, x: x, y: y), touch(2, phase, x: x + 0.15, y: y)]
    }

    @Test(arguments: [
        (0.2, 0.5, SwipeDirection.left), (0.6, 0.5, .right), (0.4, 0.8, .up), (0.4, 0.2, .down),
    ])
    func swipeIsRecognisedOncePerTouch(x: Double, y: Double, direction: SwipeDirection) {
        var pad = machine()
        #expect(pad.touches(pair(.began, x: 0.4, y: 0.5)) == nil)
        #expect(pad.touches(pair(.touching, x: x, y: y)) == .swiped(direction))
        #expect(pad.touches(pair(.touching, x: 0.4, y: 0.5)) == nil)
        #expect(pad.touches([]) == nil)
        #expect(pad.touches(pair(.began, x: 0.4, y: 0.5)) == nil)
        #expect(pad.touches(pair(.touching, x: x, y: y)) == .swiped(direction))
    }

    @Test func smallOrDiagonalMovesAreNotSwipes() {
        var pad = machine()
        _ = pad.touches(pair(.began, x: 0.4, y: 0.5))
        #expect(pad.touches(pair(.touching, x: 0.45, y: 0.5)) == nil)
        #expect(pad.touches(pair(.touching, x: 0.6, y: 0.83)) == nil)
    }

    @Test func fingersRestingBeforeTheKeyCanSwipeOnce() {
        var pad = machine()
        #expect(pad.touches(pair(.touching, x: 0.4, y: 0.5)) == nil)
        #expect(pad.touches(pair(.touching, x: 0.2, y: 0.5)) == .swiped(.left))
        #expect(pad.touches(pair(.touching, x: 0.0, y: 0.5)) == nil)
    }

    @Test func changingTheGridAbandonsAChoice() {
        var pad = machine()
        _ = pad.touches([touch(1, .began)])
        pad.setSurface(.grid(PadShape(grid: .small)))
        #expect(pad.touches([touch(1, .ended)]) == nil)
        #expect(pad.touches([touch(2, .began, x: 0.9, y: 0.1)]) == .entered(zone: 5))
    }

    private func edgeMachine() -> PadMachine {
        var pad = machine()
        pad.edges = [.left: .volume]
        return pad
    }

    @Test func aSlideOnAGridCancelsInTheMiddleToo() {
        var pad = PadMachine(surface: .grid(PadShape(grid: .large)))
        pad.edges = [.left: .volume]
        pad.press()
        _ = pad.touches([Touch(id: 1, phase: .began, x: 0.02, y: 0.4)], at: 0)
        #expect(
            pad.touches([Touch(id: 1, phase: .touching, x: 0.02, y: 0.5)], at: 0.1) == .slid(.left, steps: 1))
        #expect(pad.touches([Touch(id: 1, phase: .touching, x: 0.5, y: 0.5)], at: 0.2) == .leftSlider(.left))
        #expect(
            pad.touches([Touch(id: 1, phase: .touching, x: 0.5, y: 0.5)], at: 0.9) == .cancelledSlide(.left))
        #expect(pad.touches([], at: 1) == nil)
    }

    @Test func slidingAlongAnEdgeCountsStepsAndFiresNoZone() {
        var pad = edgeMachine()
        #expect(pad.touches([touch(1, .began, x: 0.02, y: 0.3)]) == .entered(zone: 8))
        #expect(pad.touches([touch(1, .touching, x: 0.02, y: 0.32)]) == nil)
        #expect(pad.touches([touch(1, .touching, x: 0.02, y: 0.38)]) == .slid(.left, steps: 1))
        #expect(pad.isTracking)
        #expect(pad.touches([touch(1, .touching, x: 0.02, y: 0.40)]) == nil)
        #expect(pad.touches([touch(1, .touching, x: 0.02, y: 0.49)]) == .slid(.left, steps: 2))
        #expect(pad.touches([touch(1, .touching, x: 0.02, y: 0.36)]) == .slid(.left, steps: -2))
        #expect(pad.touches([touch(1, .ended, x: 0.02, y: 0.36)]) == nil)
        #expect(pad.state == .armed)
    }

    @Test func aTapOnAnEdgeStillFires() {
        var pad = edgeMachine()
        _ = pad.touches([touch(1, .began, x: 0.02)])
        #expect(pad.touches([touch(1, .ended, x: 0.02)]) == .fired(zone: 0))
    }

    @Test func onlyATouchThatLandsOnAnActiveEdgeSlides() {
        var pad = edgeMachine()
        _ = pad.touches([touch(1, .began, x: 0.98, y: 0.9)])
        #expect(pad.touches([touch(1, .touching, x: 0.98, y: 0.5)]) == .entered(zone: 7))
        _ = pad.touches([])
        _ = pad.touches([touch(2, .began, x: 0.2, y: 0.9)])
        #expect(pad.touches([touch(2, .touching, x: 0.02, y: 0.5)]) == .entered(zone: 4))
        _ = pad.touches([])
        _ = pad.touches([touch(3, .began, x: 0.02, y: 0.9)])
        _ = pad.touches([touch(3, .touching, x: 0.2, y: 0.9)])
        #expect(pad.touches([touch(3, .touching, x: 0.02, y: 0.5)]) == .entered(zone: 4))
    }

    @Test func aSecondFingerEndsASlide() {
        var pad = edgeMachine()
        _ = pad.touches([touch(1, .began, x: 0.02, y: 0.3)])
        _ = pad.touches([touch(1, .touching, x: 0.02, y: 0.5)])
        #expect(pad.touches([touch(1, .touching, x: 0.02, y: 0.7), touch(2, .began)]) == nil)
        #expect(pad.state == .yielded)
    }

    @Test func aWideZoneIsOneZone() {
        var pad = PadMachine(surface: .grid(PadShape(grid: .large, widths: [2])))
        pad.press()
        #expect(pad.touches([touch(1, .began, x: 0.1)]) == .entered(zone: 0))
        #expect(pad.touches([touch(1, .touching, x: 0.45)]) == nil)
        #expect(pad.touches([touch(1, .touching, x: 0.6)]) == .entered(zone: 2))
        #expect(pad.touches([touch(1, .touching, x: 0.4)]) == .entered(zone: 0))
        #expect(pad.touches([]) == .fired(zone: 0))
    }

    @Test func anotherKeyCancelsUntilRelease() {
        var pad = machine()
        _ = pad.touches([touch(1, .began)])
        pad.otherKey()
        #expect(pad.state == .cancelled)
        #expect(!pad.isPadActive)
        #expect(pad.touches([touch(1, .ended)]) == nil)
        pad.press()
        #expect(pad.state == .cancelled)
        pad.release()
        pad.press()
        #expect(pad.state == .armed)
    }

    @Test func otherKeysAreIgnoredWhenIdle() {
        var pad = machine(held: false)
        pad.otherKey()
        #expect(pad.state == .idle)
    }

    @Test func driverStatesMapToPhases() {
        #expect(
            (0...7).map { Touch.Phase(driverState: $0) }
                == [.ended, .hovering, .hovering, .began, .touching, .ended, .ended, .ended])
        #expect(Touch.Phase(driverState: 99) == .ended)
    }
}
