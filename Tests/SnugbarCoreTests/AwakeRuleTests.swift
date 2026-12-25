import Foundation
import Testing

@testable import SnugbarCore

struct AwakeRuleTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Brussels") ?? .gmt
        return calendar
    }()

    /// 4 October 2026 is a Sunday.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))
            ?? .now
    }

    private func fits(_ rule: AwakeRule, _ facts: AwakeFacts = AwakeFacts(), isBusy: Bool = false) -> Bool {
        rule.fits(facts, isBusy: isBusy, now: date(4, 12), calendar: calendar)
    }

    @Test func eachKindLooksAtItsOwnFact() {
        var facts = AwakeFacts()
        var app = AwakeRule(.app, app: LinkedApp(bundleID: "a.b", name: "B"))
        let drive = AwakeRule(.drive, drive: AwakeDrive(id: "1", name: "Backup"))
        for rule in [app, drive, AwakeRule(.screen), AwakeRule(.charger), AwakeRule(.processor)] {
            #expect(!fits(rule, facts))
        }
        facts.running = ["a.b"]
        #expect(fits(app, facts))
        app.onlyInFront = true
        #expect(!fits(app, facts))
        facts.inFront = "a.b"
        #expect(fits(app, facts))
        facts.drives = ["1"]
        #expect(fits(drive, facts))
        facts.hasOtherScreen = true
        #expect(fits(AwakeRule(.screen), facts))
        #expect(fits(AwakeRule(.processor), isBusy: true))
        app.needsCharger = true
        #expect(!fits(app, facts))
        facts.isPluggedIn = true
        #expect(fits(app, facts) && fits(AwakeRule(.charger), facts))
        app.isOn = false
        #expect(!fits(app, facts))
        // Damaged: nothing chosen.
        #expect(!fits(AwakeRule(.app), facts) && !fits(AwakeRule(.drive), facts))
    }

    @Test func aTimePlanCountsDaysAndPassesMidnight() {
        var rule = AwakeRule(.schedule)
        func fits(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Bool {
            rule.fits(AwakeFacts(), isBusy: false, now: date(day, hour, minute), calendar: calendar)
        }
        // Monday to Friday, 9 to 18.
        #expect(!fits(4, 12) && fits(5, 9) && fits(9, 17, 59) && !fits(9, 18) && !fits(5, 8, 59))
        rule.days = [7]
        rule.from = 22 * 60
        rule.to = 6 * 60
        // From Saturday evening to Sunday morning.
        #expect(fits(3, 23) && fits(4, 5, 59) && !fits(4, 6) && !fits(3, 5) && !fits(4, 23))
        rule.to = rule.from
        #expect(fits(3, 0) && fits(3, 23, 59) && !fits(4, 0))
        #expect(rule.nextChange(after: date(3, 12), calendar: calendar) == date(4, 0))
        rule.from = 9 * 60
        #expect(rule.nextChange(after: date(3, 12), calendar: calendar) == date(3, 22))
        #expect(rule.nextChange(after: date(3, 22), calendar: calendar) == date(4, 9))
        rule.isOn = false
        #expect(rule.nextChange(after: date(3, 12), calendar: calendar) == nil)
    }

    @Test func onlyLongWorkCounts() {
        var meter = LoadMeter()
        for _ in 0..<5 { meter.add(0.9) }
        #expect(!meter.isBusy(above: 50))
        meter.add(0.9)
        #expect(meter.isBusy(above: 50) && meter.isBusy(above: 75))
        // A short pause of a build.
        for _ in 0..<4 { meter.add(0.05) }
        #expect(meter.isBusy(above: 50))
        for _ in 0..<18 { meter.add(0.05) }
        #expect(!meter.isBusy(above: 25))
    }

    @Test func aDownloadIsOverWhenItIsGoneOrQuiet() {
        let start = date(4, 12)
        var watch = DownloadWatch(DownloadMark(size: 1, changed: start), now: start)
        func isOver(_ changed: Date?, after seconds: TimeInterval) -> Bool {
            watch.isOver(changed.map { DownloadMark(size: 1, changed: $0) }, now: start + seconds)
        }
        #expect(!isOver(start, after: 119))
        // Some programs take the whole space first. Then only the date moves.
        #expect(!isOver(start + 119, after: 121))
        #expect(!isOver(start + 119, after: 240))
        #expect(isOver(start + 119, after: 241))
        #expect(isOver(nil, after: 0))
    }

    @Test func oneUnreadableRuleDoesNotTakeTheOthers() throws {
        let json = """
            {"awake":{"isOn":true,"rules":[{"kind":"moonlight","isOn":true},{"kind":"processor","isOn":true,
            "load":3,"days":[0,2,9],"from":-1,"to":5000}, 7, {"kind":"screen"}]}}
            """
        let awake = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)).awake
        #expect(awake.rules.map(\.kind) == [.processor, .screen])
        #expect(awake.rules[0].load == 50 && awake.rules[0].days == [2])
        #expect(awake.rules[0].from == 540 && awake.rules[0].to == 1080)
        #expect(!awake.rules[1].isOn)
        var settings = AppSettings()
        settings.awake.rules = AwakeRule.Kind.allCases.map { AwakeRule($0) }
        settings.awake.endsWithSleep = true
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)) == settings)
    }
}
