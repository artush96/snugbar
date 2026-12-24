import Testing
import ZonePadCore

@testable import ZonePad

@MainActor
struct PointerGuardTests {
    /// Acts like macOS: every "off", even a repeated one, is reported back as an event.
    private final class FakeTap {
        var isOn = false
        var reports = 0
        var changes = 0
    }

    private func make() -> (PointerGuard, FakeTap) {
        let guardian = PointerGuard()
        let tap = FakeTap()
        guardian.tapSwitch = .init(
            set: { isOn in
                tap.changes += 1
                tap.isOn = isOn
                if !isOn { tap.reports += 1 }
            }, isOn: { tap.isOn })
        return (guardian, tap)
    }

    /// Delivers waiting reports, with a limit so an endless loop fails instead of hanging.
    private func deliverReports(_ guardian: PointerGuard, _ tap: FakeTap) {
        for _ in 0..<20 where tap.reports > 0 {
            tap.reports -= 1
            _ = guardian.decide(.disabled)
        }
    }

    @Test func turningTheTapOffDoesNotLoop() {
        let (guardian, tap) = make()
        guardian.begin()
        guardian.end()
        deliverReports(guardian, tap)
        #expect(!tap.isOn)
        #expect(tap.reports == 0)
        #expect(tap.changes == 2)
    }

    @Test func aTapDisabledByMacOSComesBackDuringAHold() {
        let (guardian, tap) = make()
        guardian.begin()
        tap.isOn = false
        _ = guardian.decide(.disabled)
        #expect(tap.isOn)
    }

    @Test func aLateReportDoesNotDisturbTheNextHold() {
        let (guardian, tap) = make()
        guardian.begin()
        guardian.end()
        guardian.begin()
        #expect(guardian.decide(.scroll(.began)) == .swallow)
        deliverReports(guardian, tap)
        #expect(guardian.decide(.scroll(.moving)) == .swallow)
    }

    @Test func theTapStaysOnForTheGlideThenTurnsOff() {
        let (guardian, tap) = make()
        guardian.begin()
        _ = guardian.decide(.scroll(.began))
        guardian.end()
        #expect(tap.isOn)
        #expect(guardian.decide(.scroll(.gliding)) == .swallow)
        #expect(guardian.decide(.scroll(.glideEnded)) == .swallow)
        #expect(!tap.isOn)
    }
}
