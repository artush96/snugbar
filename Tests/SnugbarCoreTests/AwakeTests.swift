import Foundation
import Testing

@testable import SnugbarCore

struct AwakeTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func stop(
        end: Date? = nil, battery: Battery? = nil, limit: Int = 20, isHot: Bool = false
    ) -> AwakeStop? {
        AwakeRules.stop(end: end, now: now, battery: battery, limit: limit, isHot: isHot)
    }

    @Test func itEndsAtItsTime() {
        #expect(stop() == nil)
        #expect(stop(end: now.addingTimeInterval(1)) == nil)
        #expect(stop(end: now) == .time)
        // The Mac slept past the end, or the clock was set forward.
        #expect(stop(end: now.addingTimeInterval(-7200)) == .time)
    }

    @Test func aLowBatteryEndsItOnlyWithoutTheCharger() {
        #expect(stop(battery: Battery(percent: 20, isPluggedIn: false)) == nil)
        #expect(stop(battery: Battery(percent: 19, isPluggedIn: false)) == .battery)
        #expect(stop(battery: Battery(percent: 19, isPluggedIn: true)) == nil)
        #expect(stop(battery: Battery(percent: 1, isPluggedIn: false), limit: AwakeSettings.noLimit) == nil)
        #expect(stop(isHot: true) == .heat)
    }

    @Test func aTimeIsTodayOrTomorrow() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Brussels"))
        func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date? {
            calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))
        }
        let evening = try #require(date(10, 18, 0))
        #expect(AwakeRules.next(hour: 18, minute: 30, after: evening, calendar: calendar) == date(10, 18, 30))
        #expect(AwakeRules.next(hour: 7, minute: 5, after: evening, calendar: calendar) == date(11, 7, 5))
        // 02:30 doesn't exist in the night the clock goes forward.
        let night = try #require(date(29, 0, 0))
        #expect(AwakeRules.next(hour: 2, minute: 30, after: night, calendar: calendar) == date(29, 3, 0))
    }

    @Test func settingsSurviveOldAndDamagedFiles() throws {
        func read(_ json: String) throws -> AwakeSettings {
            try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)).awake
        }
        #expect(try read("{}") == AwakeSettings())
        #expect(try !read("{}").isOn)
        let damaged = #"{"awake":{"isOn":true,"length":"never","batteryLimit":-4,"showsSign":3}}"#
        var expected = AwakeSettings()
        expected.isOn = true
        #expect(try read(damaged) == expected)
        // A letter alone would be lost for typing.
        let letter = #"{"awake":{"shortcut":{"keyCode":0,"modifiers":0}}}"#
        #expect(try read(letter).shortcut == nil)
        var changed = AppSettings()
        changed.awake.length = .untilOff
        changed.awake.shortcut = Shortcut(keyCode: 0, modifiers: [.command])
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(changed)) == changed)
        #expect(ZoneAction.sequence([.tool(.toggleAwake)]).isAllowed)
    }
}
