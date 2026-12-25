import Foundation
import Testing

@testable import SnugbarCore

struct LidTests {
    private final class Mac {
        var isSleepOff = false
        var isClosed = false
        var hasMark = false
        var refuses = false
        var sleeps = 0
        func lock() -> LidLock {
            LidLock(
                LidLock.Mac(
                    isSleepOff: { self.isSleepOff },
                    setSleepOff: {
                        if self.refuses { return false }
                        self.isSleepOff = $0
                        return true
                    }, isLidClosed: { self.isClosed }, sleepNow: { self.sleeps += 1 },
                    hasMark: { self.hasMark },
                    setMark: {
                        self.hasMark = $0
                        return true
                    }))
        }
    }

    @Test func itIsGivenBackWhenNobodyAsksAgain() {
        let mac = Mac()
        let lock = mac.lock()
        #expect(lock.hold(isAtDesk: false, now: 0))
        #expect(mac.isSleepOff && mac.hasMark)
        lock.check(now: 179)
        #expect(lock.hold(isAtDesk: false, now: 179) && lock.isHeld)
        mac.isClosed = true
        lock.check(now: 358)
        #expect(mac.isSleepOff)
        lock.check(now: 359)
        #expect(!mac.isSleepOff && !mac.hasMark && !lock.isHeld && mac.sleeps == 1)
        lock.release()
        #expect(mac.sleeps == 1)
    }

    @Test func aMacAtADeskIsNotSentToSleep() {
        let mac = Mac()
        let lock = mac.lock()
        mac.isClosed = true
        #expect(lock.hold(isAtDesk: true, now: 0))
        lock.release()
        #expect(!mac.isSleepOff && mac.sleeps == 0)
    }

    @Test func whatSomeoneElseTurnedOffStaysOff() {
        let mac = Mac()
        mac.isSleepOff = true
        let lock = mac.lock()
        #expect(lock.hold(isAtDesk: false, now: 0) && !mac.hasMark)
        lock.release()
        lock.cleanUp()
        #expect(mac.isSleepOff)
    }

    @Test func aPowerCutAndARefusalAreTidiedUp() {
        let mac = Mac()
        mac.isSleepOff = true
        mac.hasMark = true
        mac.refuses = true
        mac.lock().cleanUp()
        #expect(mac.hasMark)
        mac.refuses = false
        mac.lock().cleanUp()
        #expect(!mac.isSleepOff && !mac.hasMark)
        mac.refuses = true
        #expect(!mac.lock().hold(isAtDesk: false, now: 0) && !mac.hasMark)
    }

    @Test func thereIsAlwaysALimit() {
        func may(_ closed: TimeInterval?, _ percent: Int, plugged: Bool = false, warm: Bool = false) -> Bool {
            LidRules.mayHold(
                closedFor: closed, hours: 1, battery: Battery(percent: percent, isPluggedIn: plugged),
                limit: AwakeSettings.noLimit, isWarm: warm)
        }
        #expect(may(nil, 10) && !may(nil, 9) && may(nil, 9, plugged: true))
        #expect(may(3599, 50) && !may(3600, 50) && !may(10, 50, warm: true) && may(nil, 50, warm: true))
    }

    @Test func onlyPlainNamesGetIntoTheRequirement() {
        #expect(LidRules.requirement(program: "a.b", team: "T1")?.contains("identifier \"a.b\"") == true)
        #expect(LidRules.requirement(program: "a\" or true", team: "T1") == nil)
        #expect(LidRules.requirement(program: "a.b", team: "") == nil)
    }
}
