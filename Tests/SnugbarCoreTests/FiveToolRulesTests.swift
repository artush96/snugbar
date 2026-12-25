import Foundation
import Testing

@testable import SnugbarCore

struct FiveToolRulesTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Show keys

    @Test func typedTextNeverCountsAsAShortcut() {
        func kind(
            _ command: Bool = false, _ control: Bool = false, _ option: Bool = false, special: Bool = false,
            function: Bool = false
        ) -> KeyPress.Kind {
            KeyPress.kind(
                hasCommand: command, hasControl: control, hasOption: option, isSpecial: special,
                isFunctionKey: function)
        }
        #expect(kind() == .typed)
        // @ is typed with Option on many keyboards.
        #expect(kind(false, false, true) == .typed)
        #expect(kind(false, false, true, special: true) == .shortcut)
        #expect(kind(true) == .shortcut)
        #expect(kind(false, true) == .shortcut)
        #expect(kind(special: true) == .special)
        #expect(kind(function: true) == .shortcut)
    }

    @Test func lettersJoinAndShortcutsAreCounted() {
        var stream = KeyStream()
        for (index, letter) in ["h", "i"].enumerated() {
            stream.add(KeyPress(letter, .typed), at: start + Double(index) * 0.2)
        }
        for index in 0..<3 { stream.add(KeyPress("⌘Z", .shortcut), at: start + 1 + Double(index) * 0.2) }
        stream.add(KeyPress("⌘S", .shortcut), at: start + 1.6)
        #expect(stream.captions.map(\.label) == ["hi", "⌘Z ×3", "⌘S"])
        #expect(Set(stream.captions.map(\.id)).count == 3)
        stream.add(KeyPress("⌘S", .shortcut), at: start + 5)
        #expect(stream.captions.map(\.label) == ["hi", "⌘Z ×3", "⌘S", "⌘S"])
        stream.expire(at: start + 6, after: 1.5)
        #expect(stream.captions.map(\.label) == ["⌘S"])
        stream.expire(at: start + 6.5, after: 1.5)
        #expect(stream.captions.isEmpty)
    }

    @Test func theScreenNeverFills() {
        var stream = KeyStream()
        for index in 0..<200 {
            stream.add(KeyPress("a", .typed), at: start)
            if index.isMultiple(of: 20) { stream.add(KeyPress("⌘\(index)", .shortcut), at: start) }
        }
        #expect(stream.captions.count == KeyStream.most)
        #expect(stream.captions.allSatisfy { $0.text.count <= KeyCaption.longest })
    }

    @Test func aLineIsWrittenOnceNothingCanJoinIt() {
        var lines = KeyLines()
        #expect(lines.add(KeyPress("o", .typed), at: start) == nil)
        #expect(lines.add(KeyPress("k", .typed), at: start + 0.1) == nil)
        #expect(lines.finish(at: start + 0.5) == nil)
        #expect(lines.add(KeyPress("⌘S", .shortcut), at: start + 0.6)?.label == "ok")
        #expect(lines.finish(at: start + 3)?.label == "⌘S")
        #expect(lines.finish(at: nil) == nil)
    }

    // MARK: What may be removed

    @Test(arguments: [
        "/", "/Users", "/Users/me", "/Users/me/Documents", "/Users/me/Library", "/Users/me/Library/Caches",
        "/Users/me/Library/Preferences", "/users/ME/library/KEYCHAINS/login.keychain-db", "/Users/me/.ssh/id",
        "/Users/me/.Trash/old", "/Users/me/Library/Mobile Documents/com~apple~CloudDocs/a", "/Users/me/.npm",
        "/Users/me/Library/Application Support/MobileSync/Backup", "/Users/other/Library/Caches/a",
        "/Users/me/Library/Caches/../Keychains/a", "/Users/me//Documents/a", "/Users/me/Documents/",
        "relative/a",
        "", "/Users/me2/Documents/a", "/System/Library/a", "/Library/LaunchDaemons/a.plist", "/Applications",
        "/Applications/Utilities", "/Applications/Zoom.app/Contents", "/Applications/A.app/B.app",
        "/Volumes/Disk/a", "/Users/me/Library/Developer/Xcode/DerivedData", "/usr/local/bin/a",
    ])
    func theseAreNeverRemoved(_ path: String) {
        #expect(!SafePaths(home: "/Users/me").allows(path))
    }

    @Test(arguments: [
        "/Applications/Zoom.app", "/Applications/Adobe/Reader.app", "/Users/me/Applications/A.app",
        "/Users/me/Library/Caches/us.zoom.xos", "/Users/me/Library/Preferences/us.zoom.xos.plist",
        "/Users/me/.npm/_cacache", "/Users/me/Downloads/old.dmg",
        "/Users/me/Library/Developer/Xcode/DerivedData/App-abc",
        "/Users/me/Library/Application Support/MobileSync/Backup/1234",
    ])
    func theseMayBeRemoved(_ path: String) {
        #expect(SafePaths(home: "/Users/me").allows(path))
    }

    @Test func byHandALittleMoreMayGo() {
        let paths = SafePaths(home: "/Users/me")
        for path in [
            "/Users/me/notes.txt", "/Users/me/Projects", "/Users/me/Downloads/a", "/Volumes/Disk/a",
            "/Users/me/Library/Mobile Documents/com~apple~CloudDocs/a", "/Applications/Zoom.app",
        ] { #expect(paths.allowsByHand(path), "\(path)") }
        for path in [
            "/", "/Users/me", "/Users/me/", "/Users/me/DOCUMENTS", "/Users/me/Library", "/Users/me/.ssh",
            "/Users/me/.zshrc", "/Users/me/Library/Keychains/a", "/Users/me/Library/Caches",
            "/Users/me/Library/Mobile Documents/com~apple~CloudDocs", "/Users/other/a", "/Volumes/Disk",
            "/Volumes/Disk/../../System", "/Volumes/Disk/.Trashes/a", "/System/Library/a", "/usr/local/bin/a",
            "a",
        ] { #expect(!paths.allowsByHand(path), "\(path)") }
    }

    @Test func onlyFilesOfAppsMayGoWithThePassword() {
        let paths = SafePaths(home: "/Users/me")
        for path in [
            "/Library/LaunchDaemons/com.maker.app.plist", "/Library/PrivilegedHelperTools/com.maker.app",
            "/Library/Application Support/Maker", "/private/var/db/receipts/com.maker.app.bom",
            "/Users/Shared/Maker",
        ] { #expect(paths.allowsWithPassword(path), "\(path)") }
        for path in [
            "/Library/LaunchDaemons", "/Library/LaunchDaemons/com.apple.a.plist",
            "/Library/LaunchDaemons/a/b",
            "/Library/LaunchDaemons/..", "/Library/Application Support/Apple",
            "/Library/Logs/DiagnosticReports",
            "/Library/Caches/", "/Library/Keychains/a", "/System/Library/LaunchDaemons/a.plist", "/etc/hosts",
            "/usr/local/bin/a", "/Users/other", "/Users/me/.ssh/id", "/Users/me/Library/Keychains/a", "/",
        ] { #expect(!paths.allowsWithPassword(path), "\(path)") }
    }

    // MARK: Uninstaller

    @Test func appsDeletedLongAgoAreFound() {
        let entries: [(place: LibraryPlace, name: String)] = [
            (.containers, "net.maker.Hand-Mirror"), (.scripts, "net.maker.Hand-Mirror"),
            // Only helpers are left of this one.
            (.containers, "org.gone.drive.provider"), (.scripts, "org.gone.drive.actions"),
            (.savedState, "com.old.app.savedState"), (.webStorage, "com.old.app.binarycookies"),
            // Still here, or a part of something that is.
            (.containers, "com.here.App.Widget"), (.containers, "com.HERE.app"), (.webKit, "com.label.agent"),
            // The maker has another app here, or it was only a tool.
            (.containers, "com.here.other"), (.webStorage, "com.tool.upload"),
            (.webKit, "com.adobe.cc.Install"), (.scripts, "S8EX82NJP6.com.clean.Clean5"),
            // Not apps.
            (.scripts, "group.com.gone.shared"), (.scripts, "group.com.apple.mail"),
            (.containers, "com.apple.Notes"),
            (.scripts, "groups.com.apple.podcasts"), (.scripts, "243LU875E5.groups.com.apple.podcasts"),
            (.webStorage, "org.sparkle-project.Downloader"),
            (.webStorage, "aw-watcher"), (.webStorage, "node"), (.savedState, "a..b"),
            (.containers, ".x.y.z"),
            (.preferences, "com.only.preferences.plist"), (.receipts, "org.python.Python.plist"),
        ]
        let found = OrphanRules.find(
            entries, installed: ["com.here.app", "com.label.agent", "com.adobe.Photoshop"])
        #expect(
            found.filter(\.isLikely).map(\.id) == ["com.old.app", "net.maker.Hand-Mirror", "org.gone.drive"])
        #expect(
            found.filter { !$0.isLikely }.map(\.id) == [
                "com.adobe.cc", "com.clean.Clean5", "com.here.other", "com.tool.upload",
            ])
        #expect(found.first { $0.id == "org.gone.drive" }?.places == [.containers, .scripts])
        #expect(OrphanRules.name(of: "net.maker.Hand-Mirror") == "Hand Mirror")
        #expect(OrphanRules.name(of: "com.shazam.mac") == "Shazam")
        #expect(OrphanRules.name(of: "com.parallels.desktop") == "Parallels desktop")
        // A short start that an installed app has too isn't used as the ID.
        let near = OrphanRules.find([(.containers, "io.net.ipn.old.share")], installed: ["io.net.ipn.new"])
        #expect(near.map(\.id) == ["io.net.ipn.old.share"] && near[0].isLikely == false)
    }

    @Test func partsAndOtherNamesAreFound() throws {
        let draw = AppIdentity(
            bundleID: "com.maker.app.draw", name: "Draw Pro", path: "/Applications/Draw Pro.app",
            parts: ["com.maker.helper"], otherNames: ["draw-pro"])
        func certainty(_ entry: String, _ place: LibraryPlace, _ others: [AppIdentity] = []) -> Leftover
            .Certainty?
        {
            LeftoverRules.match(entry, in: place, of: draw, others: others)?.certainty
        }
        #expect(certainty("com.maker.helper", .containers) == .sure)
        #expect(certainty("com.maker.app.draw.sfl3", .recents) == .sure)
        #expect(certainty("com.maker.app.draw-LoginHelper", .containers) == .sure)
        #expect(certainty("com.maker.app.draw.bom", .receipts) == .sure)
        #expect(certainty("Draw Pro-2026-12-25-101010.ips", .crashReports) == .sure)
        #expect(certainty("Drawing-2026-12-25-101010.ips", .crashReports) == nil)
        #expect(certainty("draw-pro-updater", .caches) == .probable)
        #expect(certainty("com.maker.DrawUpdater", .caches) == .probable)
        #expect(certainty("com.maker.write", .caches) == nil)
        #expect(certainty("com.apple.draw", .caches) == nil)
        let other = AppIdentity(
            bundleID: "com.maker.write", name: "Write", path: "/Applications/Write.app",
            parts: ["com.maker.helper"])
        #expect(certainty("com.maker.helper", .containers, [other]) != .sure)
        // A list saved by an older version.
        let old = Data(#"{"bundleID":"a.b.c","name":"C","path":"/C.app","groups":[]}"#.utf8)
        #expect(try JSONDecoder().decode(AppIdentity.self, from: old).parts.isEmpty)
    }

    private func app(_ id: String, _ name: String, _ groups: [String] = []) -> AppIdentity {
        AppIdentity(bundleID: id, name: name, path: "/Applications/\(name).app", groups: groups)
    }

    @Test func filesWithTheIDAreSure() {
        let zoom = app("us.zoom.xos", "zoom.us")
        for (entry, place) in [
            ("us.zoom.xos", LibraryPlace.caches), ("us.zoom.xos.plist", .preferences),
            ("us.zoom.xos.savedState", .savedState), ("US.zoom.XOS.binarycookies", .webStorage),
            ("us.zoom.xos.ZoomDaemon.plist", .agents), ("BJ4HAAB9B3.us.zoom.xos", .groupContainers),
            ("group.us.zoom.xos", .groupContainers),
        ] {
            #expect(
                LeftoverRules.match(entry, in: place, of: zoom, others: [])?.certainty == .sure, "\(entry)")
        }
        for entry in ["us.zoom.xosx", "us.zoom", "com.other", "xos", ".us.zoom.xos", ""] {
            #expect(LeftoverRules.match(entry, in: .preferences, of: zoom, others: []) == nil, "\(entry)")
        }
    }

    @Test func anotherAppsFilesAreNeverSure() {
        let note = app("com.maker.note", "Note")
        let pro = app("com.maker.note.pro", "Note Pro")
        #expect(
            LeftoverRules.match("com.maker.note.pro.plist", in: .preferences, of: note, others: [pro]) == nil)
        #expect(
            LeftoverRules.match("com.maker.note.pro.helper", in: .caches, of: note, others: [pro]) == nil)
        #expect(
            LeftoverRules.match("com.maker.note.helper", in: .caches, of: note, others: [pro])?.certainty
                == .sure)
        #expect(LeftoverRules.match("com.maker.note", in: .caches, of: pro, others: [note]) == nil)
        // A short ID says little about what follows it.
        #expect(
            LeftoverRules.match(
                "com.docker.helper", in: .caches, of: app("com.docker", "Docker"), others: [])?
                .certainty == .probable)
        // Another copy of the same app still needs all of it.
        for entry in ["com.maker.note", "Note", "com.maker.note.helper"] {
            #expect(LeftoverRules.match(entry, in: .support, of: note, others: [note])?.certainty == .shared)
        }
    }

    @Test func plainNamesAreOnlyProbableAndMakersAreShared() {
        let draw = app("com.maker.draw", "Draw")
        let write = app("com.maker.write", "Write")
        #expect(
            LeftoverRules.match("Draw", in: .support, of: draw, others: [])
                == Leftover(certainty: .probable, reason: .itsName))
        #expect(LeftoverRules.match("Draw", in: .preferences, of: draw, others: [])?.certainty == .probable)
        #expect(LeftoverRules.match("Draw", in: .containers, of: draw, others: []) == nil)
        #expect(LeftoverRules.match("Drawing", in: .support, of: draw, others: []) == nil)
        #expect(
            LeftoverRules.match("Maker", in: .support, of: draw, others: [write])
                == Leftover(certainty: .shared, reason: .maker))
        #expect(LeftoverRules.match("Maker", in: .support, of: draw, others: [])?.certainty == .probable)
        #expect(
            LeftoverRules.match("GitHub", in: .support, of: app("com.github.me.tool", "Tool"), others: [])?
                .certainty == .shared)
        #expect(
            LeftoverRules.match(
                "com.apple.Notes", in: .caches, of: app("com.apple.Notes", "Notes"), others: []) == nil)
        #expect(LeftoverRules.match("a", in: .caches, of: app("", "a"), others: []) == nil)
    }

    @Test func aGroupIsSharedWhileAnotherAppUsesIt() {
        let one = app("com.maker.one", "One", ["TEAM.shared"])
        let two = app("com.maker.two", "Two", ["TEAM.shared"])
        #expect(
            LeftoverRules.match("TEAM.shared", in: .groupContainers, of: one, others: [two])?.certainty
                == .shared)
        #expect(
            LeftoverRules.match("TEAM.shared", in: .groupContainers, of: one, others: [])?.certainty == .sure)
    }

    // MARK: Cleaner

    @Test func everyRulePointsInsideTheSafeArea() {
        let paths = SafePaths(home: "/Users/me")
        for rule in CleanRule.all {
            #expect(paths.allows("/Users/me/" + rule.path + (rule.takesContents ? "/x" : "")), "\(rule.path)")
            #expect(!rule.path.hasPrefix("/") && !rule.path.contains(".."))
        }
        #expect(Set(CleanRule.all.map(\.path)).count == CleanRule.all.count)
    }

    @Test func aFileHasOneRule() throws {
        let caches = try #require(CleanRule.all.first { $0.kind == .appCaches })
        #expect(caches.leaves("Library/Caches/Google"))
        #expect(caches.leaves("Library/Caches/Homebrew"))
        #expect(!caches.leaves("Library/Caches/us.zoom.xos"))
        let logs = try #require(CleanRule.all.first { $0.path == "Library/Logs" })
        #expect(logs.leaves("Library/Logs/DiagnosticReports"))
        let reports = try #require(CleanRule.all.first { $0.kind == .crashReports })
        #expect(!reports.leaves("Library/Logs/DiagnosticReports/a.ips"))
        #expect(CleanRule.isLeftAlone(cache: "com.apple.Safari"))
        #expect(CleanRule.isLeftAlone(cache: "app.snugbar.mac") && CleanRule.isLeftAlone(cache: "PassKit"))
        #expect(!CleanRule.isLeftAlone(cache: "us.zoom.xos"))
    }

    @Test func aBuildFolderNeedsProof() {
        #expect(ProjectRules.isBuild("node_modules", siblings: ["package.json"]))
        #expect(!ProjectRules.isBuild("node_modules", siblings: []))
        #expect(!ProjectRules.isBuild("build", siblings: ["package.json", "report.doc"]))
        #expect(ProjectRules.isBuild("target", siblings: ["Cargo.toml"]))
        #expect(!ProjectRules.isBuild("src", siblings: ["package.json"]))
        #expect(ProjectRules.isBuild("DerivedData", siblings: ["App.xcodeproj"]))
    }

    // MARK: Stats

    @Test func loadSurvivesFullCounters() throws {
        let before = ProcessorTicks(busy: [.max - 9, 0], idle: 100)
        let load = try #require(ProcessorTicks(busy: [40, 0], idle: 150).load(since: before))
        #expect(abs(load - 0.5) < 0.001)
        #expect(before.load(since: before) == nil)
    }

    @Test func aRestartedConnectionIsNotAPeak() throws {
        typealias Count = NetworkBytes.Count
        let before = NetworkBytes(["en0": Count(received: 1000, sent: 0), "en5": Count(received: 9, sent: 9)])
        let now = NetworkBytes([
            "en0": Count(received: 5000, sent: 200), "en5": Count(received: 3, sent: 3),
            "en7": Count(received: 1 << 40, sent: 0),
        ])
        let speed = try #require(now.speed(since: before, seconds: 2))
        #expect(speed.received == 2000)
        #expect(speed.sent == 100)
        #expect(now.speed(since: before, seconds: 0) == nil)
    }

    @Test func speedsStayShort() {
        #expect(
            [0, 850_000, 1_240_000, 9_960_000, 12_000_000, 999_600_000, -5].map(ShortNumber.speed) == [
                "0 K", "850 K", "1.2 M", "10 M", "12 M", "1.0 G", "0 K",
            ])
        #expect((0..<60).allSatisfy { ShortNumber.speed(pow(1.5, Double($0))).count <= 6 })
    }

    @Test func anAlertComesOnceAndOnlyForALongLoad() {
        var settings = StatsSettings()
        settings.tellsProcessor = true
        settings.tellsBattery = true
        var rules = StatsAlertRules()
        func ask(_ load: Double, _ seconds: Double, _ percent: Int = 50) -> [StatsAlert] {
            rules.update(
                load: load, free: 1, battery: Battery(percent: percent, isPluggedIn: true),
                settings: settings,
                at: start + seconds)
        }
        #expect(ask(1, 0) == [])
        #expect(ask(1, 299) == [])
        #expect(ask(1, 300) == [.processor])
        #expect(ask(1, 600) == [])
        #expect(ask(0.1, 700) == [])
        #expect(ask(1, 701) == [])
        #expect(ask(1, 1100, 80) == [.processor, .battery])
        #expect(ask(1, 1101, 81) == [])
    }

    @Test func theHistoryStaysShort() {
        var history = History()
        for value in 0..<500 { history.add(Double(value)) }
        #expect(history.values.count == History.capacity)
        #expect(history.values.last == 499)
    }

    // MARK: Background items

    private func file(_ values: [String: Any], _ format: PropertyListSerialization.PropertyListFormat = .xml)
        throws
        -> Data
    {
        try PropertyListSerialization.data(fromPropertyList: values, format: format, options: 0)
    }

    @Test func aJobIsReadWhateverItsFormat() throws {
        for format in [PropertyListSerialization.PropertyListFormat.xml, .binary] {
            let job = try #require(
                LaunchJob(
                    file(
                        [
                            "Label": "com.maker.agent", "ProgramArguments": ["/bin/sleep", "5"],
                            "RunAtLoad": true,
                            "KeepAlive": ["SuccessfulExit": false], "StartInterval": 60,
                            "StandardErrorPath": "/tmp/a.log", "StandardOutPath": "/tmp/a.log",
                            "AssociatedBundleIdentifiers": "com.maker.app",
                        ], format)))
            #expect(job.program == "/bin/sleep")
            #expect(job.apps == ["com.maker.app"])
            #expect(job.logs == ["/tmp/a.log"])
            #expect(job.startsAtLogin && job.staysRunning && !job.isTimed)
            #expect(job.seconds == 60)
        }
    }

    @Test func oddFilesAreNoJobs() throws {
        #expect(LaunchJob(Data()) == nil)
        #expect(LaunchJob(Data("<plist".utf8)) == nil)
        #expect(try LaunchJob(file([:])) == nil)
        #expect(LaunchJob(Data(count: LaunchJob.largestFile + 1)) == nil)
        for label in ["", "-k", "a b", "a/b", "a\nb", String(repeating: "a", count: 300)] {
            #expect(try LaunchJob(file(["Label": label])) == nil)
        }
        let odd = try LaunchJob(file(["Label": "a", "ProgramArguments": [1, 2], "StartInterval": -4]))
        #expect(odd?.program == nil)
        #expect(odd?.seconds == nil)
    }

    @Test func theStateIsReadOrUnknown() {
        let text = """
            gui/501/a = {
            \tstate = running
            \tprogram = /bin/a
            \truns = 12
            \tlast exit code = 78: EX_CONFIG
            \tendpoints = {
            \t\tstate = not running
            \t}
            }
            """
        let state = LaunchState(text)
        #expect(state.isRunning == true)
        #expect(state.lastExit == 78)
        #expect(state.runs == 12)
        let odd = LaunchState("something else")
        #expect(odd.isRunning == nil && odd.lastExit == nil && odd.runs == nil)
        #expect(LaunchState("\tlast exit code = (never exited)").lastExit == nil)
        let list =
            "\tdisabled services = {\n\t\t\"a.b\" => disabled\n\t\t\"c\" => enabled\n\t\t\"d\" => true\n\t}"
        #expect(LaunchState.turnedOff(list) == ["a.b", "d"])
    }

    @Test func brokenComesBeforeOff() throws {
        let job = try LaunchJob(file(["Label": "a"]))
        func status(_ text: String?, off: Bool = false, missing: Bool = false, job: LaunchJob?) -> JobStatus {
            JobStatus(job: job, state: text.map(LaunchState.init), isOff: off, isProgramMissing: missing)
        }
        #expect(status(nil, job: nil) == .damaged)
        #expect(status(nil, off: true, missing: true, job: job) == .programMissing)
        #expect(status("\tstate = running", off: true, job: job) == .running)
        #expect(status("\tstate = not running\n\tlast exit code = 1", job: job) == .failing(1))
        #expect(status("\tstate = not running\n\tlast exit code = -15", job: job) == .waiting)
        #expect(status("\tstate = not running\n\tlast exit code = 1", off: true, job: job) == .off)
        #expect(status("\tstate = surprised", job: job) == .unknown)
        #expect(status(nil, job: job) == .off)
    }

    // MARK: Settings

    @Test func damagedSettingsOfTheNewToolsFallBack() throws {
        let json = """
            {"keys":{"staysFor":99,"turnsOffAfter":0,"spot":"x"},"cleaner":{"kinds":["logs","x"],"largeFrom":-1},
             "stats":{"shown":["disk","x"],"interval":0},"uninstaller":{"notices":1},"background":[]}
            """
        let read = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(read.keys == KeysSettings())
        #expect(read.cleaner.kinds == [.logs])
        #expect(read.cleaner.largeFrom == 500)
        #expect(read.stats.shown == [.disk])
        #expect(read.stats.interval == 5)
        let icons = Data(#"{"ownIcons":["mirror","gone","stats"]}"#.utf8)
        #expect(try JSONDecoder().decode(AppSettings.self, from: icons).ownIcons == [.mirror])
        #expect(read.ownIcons.isEmpty)
        #expect(read.uninstaller == UninstallerSettings())
        #expect(read.background == BackgroundSettings())
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(read))
        #expect(again == read)
        // The user's own files are looked through only when chosen.
        #expect(CleanerSettings().kinds.allSatisfy { $0.group != .ownFiles })
    }
}
