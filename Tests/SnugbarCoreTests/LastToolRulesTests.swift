import Foundation
import Testing

@testable import SnugbarCore

struct LastToolRulesTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func days(_ count: Double) -> Date { now.addingTimeInterval(-count * 86_400) }

    // MARK: Archives

    @Test func listLinesAreRead() throws {
        func entry(_ line: String) -> ArchiveEntry? { ArchiveEntry(line: Array(line.utf8)) }
        #expect(
            entry("-rw-r--r--  0 501    0      300000 Dec 25 02:13 a b/my  file.txt")
                == ArchiveEntry(name: "a b/my  file.txt", size: 300_000, isFolder: false))
        #expect(entry("drwxr-xr-x  0 501    0           0 Jan  1  1970 a b/")?.isFolder == true)
        #expect(entry("lrwxr-xr-x  0 501    0           0 Dec 25 02:13 link -> /etc/hosts")?.name == "link")
        #expect(entry("-rw-r--r--  0 0 0 1 Dec 25 02:13 one\\ntwo\\\\three")?.name == "one\ntwo\\three")
        #expect(entry("-rw-r--r--  0 0 0 1 Dec 25 02:13 \\320\\237")?.name == "П")
        #expect(entry("-rw-r--r--  0 0 0 1 Dec 25 02:13 \\217\\340")?.isOdd == true)
        #expect(entry("") == nil)
        #expect(entry("bsdtar: something") == nil)
    }

    @Test func archiveNames() {
        for (name, plain) in [
            ("photos.zip", "photos"), ("Photos.TAR.GZ", "Photos"), ("a.b.tgz", "a.b"),
            ("notes.txt.gz", "notes.txt"),
            ("picture.jpg", "picture.jpg"),
        ] {
            #expect(ArchiveRules.plainName(of: name) == plain)
        }
        #expect(ArchiveRules.isSqueezedFile("notes.txt.gz"))
        #expect(!ArchiveRules.isSqueezedFile("notes.tar.gz"))
        #expect(!ArchiveRules.isArchive(".zip"))
        #expect(ArchiveRules.pattern(for: "a*[1]?\\") == "a\\*\\[1\\]\\?\\\\")
    }

    @Test func hugeResultsAreNoticed() {
        #expect(ArchiveRules.quietLimit(packed: 10) == 5_000_000_000)
        #expect(ArchiveRules.quietLimit(packed: 1_000_000_000) == 10_000_000_000)
        let endless = ArchiveEntry(name: "a", size: .max, isFolder: false)
        #expect(ArchiveRules.total(of: [endless, endless]) == .max)
    }

    @Test func freeNames() {
        let taken: Set = ["a.txt", "a 2.txt", "folder"]
        #expect(FreeName.find("a.txt", isTaken: taken.contains) == "a 3.txt")
        #expect(FreeName.find("folder", isTaken: taken.contains) == "folder 2")
        #expect(FreeName.find("b", isTaken: taken.contains) == "b")
    }

    // MARK: Folder rules

    private func rule(_ conditions: [RuleCondition], _ actions: [RuleAction] = [RuleAction(.trash)])
        -> FileRule
    {
        FileRule(name: "Rule", conditions: conditions, actions: actions)
    }

    @Test func everyConditionFits() {
        let facts = FileFacts(
            name: "Invoice 12.PDF", kind: .document, size: 5_000_000, added: days(31), changed: days(2),
            opened: nil, sources: ["https://shop.example.com/a"], tags: ["Work"], words: "Total: 12 €")
        for (condition, fits) in [
            (RuleCondition(.name, text: "receipt, invoice"), true),
            (RuleCondition(.name, text: "pdf"), false),
            (RuleCondition(.ending, text: ".pdf, doc"), true), (RuleCondition(.ending, text: "df"), false),
            (RuleCondition(.kind, kind: .document), true), (RuleCondition(.kind, kind: .image), false),
            (RuleCondition(.largerThan, number: 4), true), (RuleCondition(.largerThan, number: 5), false),
            (RuleCondition(.smallerThan, number: 6), true), (RuleCondition(.added, number: 31), true),
            (RuleCondition(.added, number: 32), false), (RuleCondition(.changed, number: 3), false),
            // Not known is never true.
            (RuleCondition(.opened, number: 1), false), (RuleCondition(.source, text: "example.com"), true),
            (RuleCondition(.tag, text: "work"), true), (RuleCondition(.tag, text: "wor"), false),
            (RuleCondition(.words, text: "total"), true), (RuleCondition(.name, text: " , "), false),
        ] {
            #expect(rule([condition]).matches(facts, now: now) == fits, "\(condition)")
        }
    }

    @Test func allOrAnyConditions() {
        let facts = FileFacts(name: "a.png", kind: .image)
        var both = rule([RuleCondition(.kind, kind: .image), RuleCondition(.name, text: "b")])
        #expect(!both.matches(facts, now: now))
        both.needsAll = false
        #expect(both.matches(facts, now: now))
        #expect(!rule([]).matches(facts, now: now))
        #expect(!rule([RuleCondition(.kind)], []).matches(facts, now: now))
        #expect(!rule([RuleCondition(.kind)], [RuleAction(.trash), RuleAction(.tell)]).isComplete)
        #expect(!rule([RuleCondition(.kind)], [RuleAction(.rename, "same")]).isComplete)
    }

    @Test func waitingForAge() {
        let facts = FileFacts(name: "a.dmg", kind: .installer, added: days(10), changed: days(20))
        let aged = rule([RuleCondition(.kind, kind: .installer), RuleCondition(.added, number: 30)])
        #expect(aged.due(facts, now: now) == days(-20))
        #expect(aged.due(FileFacts(name: "a", kind: .image, added: days(10)), now: now) == nil)
        #expect(aged.due(FileFacts(name: "a", kind: .installer, added: days(40)), now: now) == nil)
    }

    @Test func namePatterns() {
        let date = Calendar(identifier: .gregorian).date(
            from: DateComponents(year: 2026, month: 3, day: 7, hour: 12))!
        #expect(NamePattern.apply("{date} {name}", to: "a.b.txt", date: date) == "2026-03-07 a.b.txt")
        #expect(NamePattern.apply("x/{name}:y", to: "a.txt", date: date) == "x-a-y.txt")
        #expect(NamePattern.apply("..{name}", to: "a", date: date) == "a")
        #expect(NamePattern.apply("{name}", to: "{date}.txt", date: date) == "{date}.txt")
        let long = NamePattern.apply(
            "{name}{name}", to: String(repeating: "ж", count: 100) + ".txt", date: date)
        #expect(long.utf8.count < 255 && long.hasSuffix(".txt"))
        #expect(NamePattern.month(date) == "2026-03")
    }

    @Test func placesForRules() {
        let places = RulePlaces(home: "/Users/me")
        for path in ["/Users/me/Downloads", "/Users/me/a/b", "/Volumes/Disk/in"] {
            #expect(places.canWatch(path))
        }
        for path in [
            "/Users/me", "/Users/me/", "/Users/me/Library", "/Users/me/library/Mail", "/Users/me/.ssh",
            "/Volumes/Disk",
            "/", "/Applications", "/Users/you/Downloads", "/Users/me/a/../..", "/Users/me/Music/x.app",
            "/Users/me/Library/Mobile Documents/com~apple~CloudDocs/a",
        ] {
            #expect(!places.canWatch(path), "\(path)")
        }
        #expect(places.canReceive("/Users/me/Library/Mobile Documents/com~apple~CloudDocs/a"))
        #expect(!places.canReceive("/Users/me/Library/Mail"))
    }

    @Test func circlesAreRefused() {
        let places = RulePlaces(home: "/Users/me")
        func to(_ folder: String, isOn: Bool = true) -> FileRule {
            var rule = rule([RuleCondition(.kind)], [RuleAction(.move, "/Users/me/\(folder)")])
            rule.isOn = isOn
            return rule
        }
        func folder(_ name: String, _ rules: FileRule...) -> RuleFolder {
            RuleFolder(path: "/Users/me/\(name)", rules: rules)
        }
        let start = "/Users/me/a"
        #expect(places.problem(of: to("b"), in: start, all: [folder("b", to("c"))]) == nil)
        #expect(places.problem(of: to("A"), in: start, all: []) == .sameFolder)
        #expect(places.problem(of: to("b"), in: start, all: [folder("b", to("a"))]) == .loop)
        #expect(places.problem(of: to("b"), in: start, all: [folder("b", to("a", isOn: false))]) == nil)
        #expect(
            places.problem(of: to("b"), in: start, all: [folder("b", to("c")), folder("c", to("a"))]) == .loop
        )
        // A circle somewhere else doesn't hang.
        #expect(
            places.problem(of: to("b"), in: start, all: [folder("b", to("c")), folder("c", to("b"))]) == nil)
        #expect(places.problem(of: to("Library/x"), in: start, all: []) == .folderNotAllowed)
        #expect(places.problem(of: rule([]), in: start, all: []) == .notComplete)
    }

    @Test func unfinishedFiles() {
        for name in ["a.crdownload", "a.zip.part", ".hidden", "~$letter.docx"] {
            #expect(UnfinishedFile.isOne(name))
        }
        #expect(!UnfinishedFile.isOne("a.zip"))
    }

    // MARK: Notch

    @Test func notchPlaces() throws {
        let screen = CGRect(x: 0, y: 0, width: 1710, height: 1107)
        let left = CGRect(x: 0, y: 1073.5, width: 762.5, height: 33.5)
        let right = CGRect(x: 947.5, y: 1073.5, width: 762.5, height: 33.5)
        let place = try #require(
            NotchPlace(screen: screen, bar: 33.5, left: left, right: right, pill: nil))
        #expect(place.closed == CGRect(x: 762.5, y: 1073.5, width: 185, height: 33.5))
        let open = place.opened(CGSize(width: 520, height: 200))
        #expect(open.maxY == 1073.5 && open.midX == place.closed.midX)
        #expect(place.signs(width: 40).maxX == place.closed.minX)
        #expect(NotchPlace(screen: screen, bar: 24, left: nil, right: nil, pill: nil) == nil)
        // A second screen, left of the first.
        let other = CGRect(x: -400, y: 200, width: 400, height: 300)
        let pill = try #require(
            NotchPlace(
                screen: other, bar: 24, left: nil, right: nil, pill: CGSize(width: 120, height: 8)))
        #expect(!pill.hasNotch && pill.closed == CGRect(x: -260, y: 492, width: 120, height: 8))
        #expect(
            pill.opened(CGSize(width: 520, height: 200)) == CGRect(x: -400, y: 276, width: 400, height: 200))
    }

    @Test func countdowns() {
        var countdown = Countdown()
        countdown.pause(at: now)
        countdown.resume(at: now)
        #expect(countdown == Countdown())
        countdown.start(minutes: 5, at: now)
        countdown.pause(at: now.addingTimeInterval(60))
        #expect(countdown.left(at: now.addingTimeInterval(9999)) == 240)
        countdown.resume(at: now.addingTimeInterval(1000))
        #expect(countdown.end == now.addingTimeInterval(1240))
        countdown.cancel()
        #expect(!countdown.isRunning && !countdown.isPaused)
    }

    @Test func shelfForgets() {
        var shelf = Shelf()
        shelf.add(["/a", "/b"], at: days(2))
        shelf.add(["/b"], at: now)
        #expect(shelf.items.map(\.path) == ["/b", "/a"])
        #expect(shelf.due(after: 24) == days(1))
        shelf.forget(after: 0, now: now)
        #expect(shelf.items.count == 2)
        shelf.forget(after: 24, now: now)
        #expect(shelf.items.map(\.path) == ["/b"])
        shelf.add((0..<50).map { "/\($0)" }, at: now)
        #expect(shelf.items.count == Shelf.most)
    }

    @Test func meetingLinks() {
        #expect(
            MeetingLink.find(in: [nil, "Room 4", "Join: <https://us02web.zoom.us/j/1?pwd=a>."])?
                .absoluteString
                == "https://us02web.zoom.us/j/1?pwd=a")
        for text in [
            "https://zoom.us.evil.com/j", "http://zoom.us/j", "zoommtg://zoom.us/j", "https://notzoom.us",
        ] {
            #expect(MeetingLink.find(in: [text]) == nil)
        }
    }

    // MARK: Settings

    @Test func settingsComeBackAndOldOnesLoad() throws {
        var settings = AppSettings()
        settings.archives.types = [.zip]
        settings.archives.ownersBefore = ["a": "b"]
        settings.rules.folders = [
            RuleFolder(
                path: "/a", rules: [rule([RuleCondition(.kind, kind: .image)], [RuleAction(.move, "/b")])])
        ]
        settings.notch.cards = [.timer]
        settings.notch.signs = [.charging]
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(AppSettings.self, from: data) == settings)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(!old.archives.isOn && !old.rules.isOn && !old.notch.isOn)
    }

    @Test func aRuleThatIsNotUnderstoodIsLeftOut() throws {
        let good =
            #"{"name":"Good","conditions":[{"subject":"name","text":"a"}],"actions":[{"verb":"trash"}]}"#
        let new =
            #"{"name":"New","isOn":true,"conditions":[{"subject":"name","text":"a"},{"subject":"moon"}],"actions":[{"verb":"trash"}]}"#
        let kind =
            #"{"name":"Kind","isOn":true,"conditions":[{"subject":"kind","kind":"comet"}],"actions":[{"verb":"trash"}]}"#
        let text = #"{"rules":{"folders":[{"path":"/a","rules":[\#(good),\#(new),\#(kind)]}],"wait":7}}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(text.utf8))
        #expect(settings.rules.folders.first?.rules.map(\.name) == ["Good"])
        #expect(settings.rules.folders.first?.rules.first?.isOn == false)
        #expect(settings.rules.wait == 1)
    }
}
