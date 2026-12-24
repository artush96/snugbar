import Testing

@testable import ZonePadCore

struct PadMachineTests {
    private func machine(held: Bool = true) -> PadMachine {
        var machine = PadMachine(grid: PadGrid(columns: 4, rows: 3))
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

    @Test func twoFingersYieldToMacOSUntilAllLift() {
        var pad = machine()
        _ = pad.touches([touch(1, .began)])
        #expect(pad.touches([touch(1, .touching), touch(2, .began)]) == nil)
        #expect(pad.state == .yielded)
        #expect(pad.touches([touch(1, .ended), touch(2, .touching)]) == nil)
        #expect(pad.state == .yielded)
        #expect(pad.touches([]) == nil)
        #expect(pad.state == .armed)
    }

    @Test func twoFingersLandingTogetherNeverFire() {
        var pad = machine()
        #expect(pad.touches([touch(1, .began), touch(2, .began)]) == nil)
        #expect(pad.state == .yielded)
        #expect(pad.touches([]) == nil)
    }

    @Test func swappingFingersInOneFrameDoesNotFire() {
        var pad = machine()
        _ = pad.touches([touch(1, .began)])
        #expect(pad.touches([touch(1, .ended), touch(2, .began)]) == nil)
        #expect(pad.state == .yielded)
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
