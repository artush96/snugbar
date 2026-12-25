import AppKit
import SnugbarCore
import Testing

@testable import Snugbar

@MainActor
@Suite(.serialized)
struct LastToolTests {
    private final class Clock { var now = Date.now }
    private let mac = TemporaryMac()
    private let store: ConfigStore
    private let clock = Clock()

    init() throws {
        store = ConfigStore(file: mac.data.appending(path: "config.json"))
        for name in ["in", "out"] {
            try FileManager.default.createDirectory(
                atPath: mac.home + "/" + name, withIntermediateDirectories: true)
        }
    }

    private var inbox: String { mac.home + "/in" }
    private var outbox: String { mac.home + "/out" }

    private func wait(until done: () -> Bool) async {
        for _ in 0..<1000 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    // MARK: Archives

    private func shell(_ tool: String, _ arguments: [String], in folder: String) async throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.currentDirectoryURL = URL(filePath: folder)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let end = ProcessEnd(of: process)
        try process.run()
        await end.wait()
        #expect(process.terminationStatus == 0)
    }

    /// A tar file with names that no honest program writes.
    private func tar(_ entries: [(name: String, link: String?, text: String)]) -> Data {
        var data = Data()
        for entry in entries {
            var header = [UInt8](repeating: 0, count: 512)
            func put(_ text: String, _ place: Int) {
                header.replaceSubrange(place..<(place + text.utf8.count), with: Array(text.utf8))
            }
            put(entry.name, 0)
            put("0000644\0", 100)
            put("0000000\0", 108)
            put("0000000\0", 116)
            put(String(format: "%011o\0", entry.link == nil ? entry.text.utf8.count : 0), 124)
            put("00000000000\0", 136)
            put("        ", 148)
            put(entry.link == nil ? "0" : "2", 156)
            put(entry.link ?? "", 157)
            put("ustar\u{0}00", 257)
            put(String(format: "%06o\0 ", header.reduce(0) { $0 + Int($1) }), 148)
            data += header
            if entry.link == nil {
                data += Data(entry.text.utf8)
                data += Data(count: (512 - entry.text.utf8.count % 512) % 512)
            }
        }
        return data + Data(count: 1024)
    }

    private func makeArchives(_ program: ArchiveProgram = .test()) -> Archives {
        Archives(
            settings: store, program: program, owners: FakeOwners(), appID: "own", folder: mac.data,
            home: mac.home, trash: mac.trash, reveal: { _ in })
    }

    private func unpack(_ name: String, _ change: (inout ArchiveProgram.Request) -> Void = { _ in })
        async throws
        -> ArchiveProgram.Result
    {
        var request = ArchiveProgram.Request(
            file: URL(filePath: inbox + "/" + name), folder: URL(filePath: outbox))
        change(&request)
        return try await ArchiveProgram.test().unpack(request)
    }

    /// Nothing hidden may stay. It goes a moment after the answer.
    private func expectClean(_ folder: String) async {
        await wait { !Files.names(in: folder).contains { $0.hasPrefix(".snugbar") } }
        #expect(!Files.names(in: folder).contains { $0.hasPrefix(".snugbar") })
    }

    @Test func packAndUnpack() async throws {
        try mac.write(inbox + "/a b/one.txt")
        try mac.write(inbox + "/@two*")
        try mac.write(inbox + "/-three")
        let files = ["a b", "@two*", "-three"].map { URL(filePath: inbox + "/" + $0) }
        for asZip in [true, false] {
            let archive = try await ArchiveProgram.test().pack(files, asZip: asZip)
            #expect(archive.lastPathComponent == (asZip ? "in.zip" : "in.tar.gz"))
            let list = try await ArchiveProgram.test().list(archive)
            #expect(list.entries.contains(ArchiveEntry(name: "a b/one.txt", size: 4, isFolder: false)))
            let result = try await unpack(archive.lastPathComponent)
            #expect(result.isComplete)
            #expect(result.place.lastPathComponent == (asZip ? "in" : "in 2"))
            let names = Files.names(in: result.place.path(percentEncoded: false)).sorted()
            #expect(names == ["-three", "@two*", "a b"])
        }
        // Again: the name is taken, and nothing is replaced.
        #expect(try await ArchiveProgram.test().pack(files, asZip: true).lastPathComponent == "in 2.zip")
        await expectClean(inbox)
        await expectClean(outbox)
    }

    @Test func oneThingComesOutAloneAndSomeCanBeChosen() async throws {
        try mac.write(inbox + "/x/a*.txt")
        try mac.write(inbox + "/x/ab.txt")
        _ = try await ArchiveProgram.test().pack([URL(filePath: inbox + "/x")], asZip: true)
        #expect(try await unpack("x.zip").place.path(percentEncoded: false).hasSuffix("/out/x"))
        let some = try await unpack("x.zip") { $0.names = ["x/a*.txt"] }
        #expect(some.place.lastPathComponent == "x 2")
        #expect(Files.names(in: some.place.path(percentEncoded: false)) == ["a*.txt"])
        #expect(try await unpack("x.zip") { $0.alwaysMakesFolder = true }.place.lastPathComponent == "x 3")
    }

    @Test func theDownloadMarkStaysOnEverything() async throws {
        try mac.write(inbox + "/x/Tool.app/Contents/MacOS/tool")
        chmod(inbox + "/x/Tool.app/Contents/MacOS/tool", 0o555)
        let archive = try await ArchiveProgram.test().pack([URL(filePath: inbox + "/x")], asZip: true)
        let mark = Data("0081;65f0;Safari;ABC".utf8)
        let path = archive.path(percentEncoded: false)
        #expect(
            mark.withUnsafeBytes { setxattr(path, "com.apple.quarantine", $0.baseAddress, $0.count, 0, 0) }
                == 0)
        let place = try await unpack("x.zip").place.path(percentEncoded: false)
        for inside in ["", "/Tool.app", "/Tool.app/Contents/MacOS/tool"] {
            #expect(ArchiveProgram.mark(of: place + inside) != nil, "\(inside)")
        }
        #expect(access(place + "/Tool.app/Contents/MacOS/tool", W_OK) != 0)
    }

    @Test func namesCannotLeaveTheFolder() async throws {
        try mac.write(
            inbox + "/evil.tar",
            tar([
                ("../up.txt", nil, "bad"), (mac.home + "/abs.txt", nil, "bad"), ("way", outbox, ""),
                ("way/through.txt", nil, "bad"), ("fine.txt", nil, "good"),
            ]))
        let result = try await unpack("evil.tar")
        #expect(!result.isComplete)
        #expect(mac.exists(result.place.path(percentEncoded: false) + "/fine.txt"))
        for path in ["/up.txt", "/out/up.txt", "/abs.txt", "/out/through.txt"] {
            #expect(!mac.exists(mac.home + path))
        }
        #expect(Files.names(in: outbox).filter { !$0.hasPrefix(".") } == ["evil"])
    }

    @Test func passwords() async throws {
        try mac.write(inbox + "/secret.txt", Data("hidden".utf8))
        try mac.write(inbox + "/more.txt", Data("hidden".utf8))
        try await shell("/usr/bin/zip", ["-q", "-P", "right", "s.zip", "secret.txt", "more.txt"], in: inbox)
        await #expect(throws: ArchiveFailure.needsPassword(isWrong: false)) { try await unpack("s.zip") }
        await #expect(throws: ArchiveFailure.needsPassword(isWrong: true)) {
            try await unpack("s.zip") { $0.password = "wrong" }
        }
        #expect(Files.names(in: outbox).filter { !$0.hasPrefix(".") }.isEmpty)
        let place = try await unpack("s.zip") { $0.password = "right" }.place.path(percentEncoded: false)
        #expect(try String(contentsOfFile: place + "/secret.txt", encoding: .utf8) == "hidden")
        // A 7z file made with a password.
        let locked = try #require(Data(base64Encoded: Self.lockedSevenZip))
        try mac.write(inbox + "/l.7z", locked)
        await #expect(throws: ArchiveFailure.lockNotSupported) {
            try await unpack("l.7z") { $0.password = "abc" }
        }
        await expectClean(outbox)
    }

    private static let lockedSevenZip =
        "N3q8ryccAARN6Vz6EAAAAAAAAABqAAAAAAAAALqN3vIoxlggAlc0h435ho5kPEzYAQQGAAEJEAAHCwEA"
        + "AiQG8QcBElMPUnI75V7HEVxWuf1KNTgjfyEhAQABAAwHAwAICgF6em/tAAAFARkBABEVAHMAbQBhAGwA"
        + "bAAuAHQAeAB0AAAAFAoBAOSVg1IPlN0BFQYBACCApIEAAA=="

    @Test func oldNames() async throws {
        try mac.write(inbox + "/XXXXXX.txt")
        try await shell("/usr/bin/zip", ["-q", "-X", "o.zip", "XXXXXX.txt"], in: inbox)
        var data = try Data(contentsOf: URL(filePath: inbox + "/o.zip"))
        // "Привет" as DOS wrote it.
        while let place = data.firstRange(of: Data("XXXXXX".utf8)) {
            data.replaceSubrange(place, with: [0x8F, 0xE0, 0xA8, 0xA2, 0xA5, 0xE2])
        }
        try mac.write(inbox + "/o.zip", data)
        let program = ArchiveProgram.test()
        let file = URL(filePath: inbox + "/o.zip")
        #expect(try await program.list(file).hasOddNames)
        #expect(try await program.list(file, encoding: .cyrillicDOS).entries.map(\.name) == ["Привет.txt"])
        await #expect(throws: ArchiveFailure.oddNames) { try await unpack("o.zip") }
        #expect(
            try await unpack("o.zip") { $0.encoding = .cyrillicDOS }.place.lastPathComponent == "Привет.txt")
    }

    @Test func damagedCutAndSqueezedFiles() async throws {
        try mac.write(inbox + "/no.zip", Data("this is no archive".utf8))
        await #expect(throws: ArchiveFailure.notReadable) {
            try await ArchiveProgram.test().list(URL(filePath: inbox + "/no.zip"))
        }
        await #expect(throws: ArchiveFailure.notReadable) {
            try await ArchiveProgram.test().list(URL(filePath: inbox + "/missing.zip"))
        }
        try mac.write(inbox + "/notes.txt", Data("hello".utf8))
        try await shell("/usr/bin/gzip", ["notes.txt"], in: inbox)
        let place = try await unpack("notes.txt.gz").place
        #expect(try String(contentsOf: place, encoding: .utf8) == "hello")
        var random = SystemRandomNumberGenerator()
        try mac.write(
            inbox + "/big.bin", Data((0..<200_000).map { _ in UInt8.random(in: 0...255, using: &random) }))
        let whole = try await ArchiveProgram.test().pack([URL(filePath: inbox + "/big.bin")], asZip: false)
        try Data(contentsOf: whole).prefix(90_000).write(to: URL(filePath: inbox + "/cut.tar.gz"))
        #expect(try await !unpack("cut.tar.gz").isComplete)
        await expectClean(outbox)
    }

    @Test func stoppingAndLimitsLeaveNothing() async throws {
        for index in 0..<3000 { try mac.write(inbox + "/many/\(index)") }
        _ = try await ArchiveProgram.test().pack([URL(filePath: inbox + "/many")], asZip: false)
        let request = ArchiveProgram.Request(
            file: URL(filePath: inbox + "/many.tar.gz"), folder: URL(filePath: outbox))
        let program = ArchiveProgram.test()
        let work = Task { try await program.unpack(request) { _ in program.stop() } }
        await #expect(throws: ArchiveFailure.stopped) { try await work.value }
        await expectClean(outbox)
        #expect(Files.names(in: outbox).isEmpty)
    }

    @Test func aBombIsStoppedWhileItGrows() async throws {
        let program = ArchiveProgram(program: ArchiveProgram.ownProgram) { _ in 1_000_000 }
        // Random, because APFS would give zeros no space in some cases.
        var data = Data(count: 60_000_000)
        data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
        try mac.write(inbox + "/b.bin", data)
        for index in 0..<12 {
            try FileManager.default.copyItem(
                atPath: inbox + "/b.bin", toPath: inbox + "/copy\(index)")
        }
        let files = (0..<12).map { URL(filePath: inbox + "/copy\($0)") }
        try await shell(
            "/usr/bin/bsdtar", ["-cf", "bomb.tar"] + files.map(\.lastPathComponent), in: inbox)
        let request = ArchiveProgram.Request(
            file: URL(filePath: inbox + "/bomb.tar"), folder: URL(filePath: outbox))
        do {
            // Finished before the first look at the disk on a fast Mac. Then there was no danger either.
            _ = try await program.unpack(request)
        } catch let failure {
            guard case .tooLarge = failure else {
                Issue.record("\(failure)")
                return
            }
            #expect(Files.names(in: outbox).filter { !$0.hasPrefix(".") }.isEmpty)
        }
        await expectClean(outbox)
    }

    @Test func aDoubleClickUnpacksAndCleansUp() async throws {
        try mac.write(inbox + "/x/a")
        let archive = try await ArchiveProgram.test().pack([URL(filePath: inbox + "/x")], asZip: true)
        store.edit { $0.settings.archives.trashesArchive = true }
        let tool = makeArchives()
        tool.open([archive], isQuiet: true)
        await wait { if case .done = tool.state { true } else { false } }
        #expect(tool.state == .done(URL(filePath: inbox + "/x 2"), isComplete: true))
        #expect(!mac.exists(archive.path(percentEncoded: false)))
        #expect(tool.removed.groups.count == 1)
        tool.stop()
    }

    @Test func aQuestionOpensTheWindow() async throws {
        try mac.write(inbox + "/a.txt")
        try await shell("/usr/bin/zip", ["-q", "-P", "right", "s.zip", "a.txt"], in: inbox)
        var opened = 0
        let tool = Archives(
            settings: store, program: .test(), owners: FakeOwners(), appID: "own", folder: mac.data,
            home: mac.home, trash: mac.trash, reveal: { _ in }, openWindow: { opened += 1 })
        tool.open([URL(filePath: inbox + "/s.zip")], isQuiet: true)
        await wait { tool.state == .failed(.needsPassword(isWrong: false)) }
        #expect(opened == 1)
        tool.password = "right"
        await tool.tryAgain()
        #expect(tool.state == .done(URL(filePath: inbox + "/a 2.txt"), isComplete: true))
        tool.stop()
    }

    @Test func fileTypesGoBack() async {
        let owners = FakeOwners()
        owners.all = ["public.zip-archive": "com.other.app"]
        let tool = Archives(
            settings: store, program: .test(), owners: owners, appID: "own", folder: mac.data, home: mac.home,
            trash: mac.trash, reveal: { _ in })
        await tool.setOpens(.zip, true)
        #expect(owners.all["public.zip-archive"] == "own")
        #expect(store.settings.archives.types == [.zip])
        tool.stop()
        tool.forget()
        await wait { store.settings.archives.types.isEmpty }
        #expect(owners.all["public.zip-archive"] == "com.other.app")
        #expect(store.settings.archives.ownersBefore.isEmpty)
        // Given to a third app in the meantime: that stays.
        await tool.setOpens(.zip, true)
        owners.all["public.zip-archive"] = "com.third.app"
        await tool.setOpens(.zip, false)
        #expect(owners.all["public.zip-archive"] == "com.third.app")
        owners.refuses = true
        await tool.setOpens(.zip, true)
        #expect(tool.refusedType == .zip && store.settings.archives.types.isEmpty)
    }

    // MARK: Folder rules

    private func makeRules(ask: ((FolderRules.Held) -> Void)? = { _ in }) -> FolderRules {
        FolderRules(
            settings: store, home: mac.home, folder: mac.data.appending(path: "Rules"), trash: mac.trash,
            program: .test(), now: { [clock] in clock.now }, tell: { _, _ in },
            runShortcut: { _, _ in false },
            ask: ask)
    }

    /// Later than the wait after the last change.
    private func pass(_ seconds: TimeInterval = 120) { clock.now += seconds }

    private func setRules(_ rules: FileRule..., other: [FileRule] = []) {
        store.edit {
            $0.settings.rules.isOn = true
            $0.settings.rules.folders = [
                RuleFolder(path: inbox, rules: rules.map { on($0) }),
                RuleFolder(path: outbox, rules: other.map { on($0) }),
            ]
        }
    }

    private func on(_ rule: FileRule) -> FileRule {
        var rule = rule
        rule.isOn = true
        return rule
    }

    private func named(_ word: String, _ actions: RuleAction...) -> FileRule {
        FileRule(name: word, conditions: [RuleCondition(.name, text: word)], actions: actions)
    }

    @Test func aRuleMovesAndCanBeUndone() async throws {
        setRules(
            named(
                "bill", RuleAction(.rename, "New {name}"), RuleAction(.tag, "Work"), RuleAction(.move, outbox)
            ))
        try mac.write(inbox + "/bill.txt")
        try mac.write(inbox + "/other.txt")
        try mac.write(inbox + "/bill.crdownload")
        try mac.write(outbox + "/New bill.txt", Data("older".utf8))
        let tool = makeRules()
        tool.settingsChanged()
        // Not before it was quiet for a minute.
        await tool.check()
        #expect(tool.diary.isEmpty && mac.exists(inbox + "/bill.txt"))
        pass()
        await tool.check()
        #expect(Set(Files.names(in: inbox)) == ["other.txt", "bill.crdownload"])
        #expect(Set(Files.names(in: outbox)) == ["New bill.txt", "New bill 2.txt"])
        #expect(RuleFiles.facts(outbox + "/New bill 2.txt", withSize: false)?.tags == ["Work"])
        #expect(try String(contentsOfFile: outbox + "/New bill.txt", encoding: .utf8) == "older")
        // Known after a restart too.
        tool.stop()
        let again = makeRules()
        #expect(again.diary == tool.diary)
        await again.undo(Set(again.diary.map(\.id)))
        #expect(again.diary.first?.isUndone == true && again.stayed == 0)
        #expect(RuleFiles.facts(inbox + "/bill.txt", withSize: false)?.tags == [])
        // It stays back.
        pass()
        await again.check()
        #expect(mac.exists(inbox + "/bill.txt"))
        again.stop()
    }

    @Test func undoNeverReplaces() async throws {
        setRules(named("a", RuleAction(.move, outbox)))
        try mac.write(inbox + "/a.txt")
        let tool = makeRules()
        tool.settingsChanged()
        pass()
        await tool.check()
        try mac.write(inbox + "/a.txt", Data("new".utf8))
        await tool.undo(Set(tool.diary.map(\.id)))
        #expect(tool.stayed == 1 && tool.diary.first?.isUndone == false)
        #expect(try String(contentsOfFile: inbox + "/a.txt", encoding: .utf8) == "new")
        #expect(mac.exists(outbox + "/a.txt"))
        tool.stop()
    }

    @Test func trashCopySortAndUnpack() async throws {
        setRules(
            named("old", RuleAction(.trash)), named("twice", RuleAction(.copy, outbox)),
            named("sort", RuleAction(.sortByKind)), named("pack", RuleAction(.unpack), RuleAction(.trash)))
        for name in ["old.txt", "twice.txt", "sort.png"] { try mac.write(inbox + "/" + name) }
        try mac.write(mac.home + "/work/inside.txt")
        let archive = try await ArchiveProgram.test().pack(
            [URL(filePath: mac.home + "/work/inside.txt")], asZip: true)
        try FileManager.default.moveItem(
            atPath: archive.path(percentEncoded: false), toPath: inbox + "/pack.zip")
        let tool = makeRules()
        tool.settingsChanged()
        pass()
        await tool.check()
        #expect(tool.diary.allSatisfy { $0.failure == nil }, "\(tool.diary)")
        #expect(Set(Files.names(in: inbox)) == ["twice.txt", "Pictures", "inside.txt"])
        #expect(Files.names(in: inbox + "/Pictures") == ["sort.png"])
        #expect(Files.names(in: outbox) == ["twice.txt"])
        // Once is enough.
        pass()
        await tool.check()
        #expect(Files.names(in: outbox) == ["twice.txt"])
        await tool.undo(Set(tool.diary.map(\.id)))
        #expect(tool.stayed == 0)
        #expect(Set(Files.names(in: inbox)) == ["old.txt", "twice.txt", "Pictures", "sort.png", "pack.zip"])
        #expect(Files.names(in: outbox).isEmpty)
        tool.stop()
    }

    @Test func aFailureStopsTheRest() async throws {
        setRules(
            named("a", RuleAction(.shortcut, "id"), RuleAction(.trash)),
            named("b", RuleAction(.move, mac.home + "/none")))
        try mac.write(inbox + "/a.txt")
        try mac.write(inbox + "/b.txt")
        let tool = makeRules()
        tool.settingsChanged()
        pass()
        await tool.check()
        #expect(Set(tool.diary.compactMap(\.failure)) == [.shortcut, .folderMissing])
        #expect(Files.names(in: inbox).count == 2)
        #expect(!mac.exists(mac.home + "/none"))
        // Not again and again.
        pass()
        await tool.check()
        #expect(tool.diary.count == 2)
        tool.stop()
    }

    @Test func filesPassThroughSeveralFoldersButNotInCircles() async throws {
        let third = mac.home + "/third"
        try FileManager.default.createDirectory(atPath: third, withIntermediateDirectories: true)
        setRules(named("a", RuleAction(.move, outbox)), other: [named("a", RuleAction(.move, third))])
        try mac.write(inbox + "/a.txt")
        let tool = makeRules()
        tool.settingsChanged()
        pass()
        await tool.check()
        pass()
        await tool.check()
        #expect(Files.names(in: third) == ["a.txt"])
        tool.stop()
        setRules(named("a", RuleAction(.move, outbox)), other: [named("a", RuleAction(.move, inbox))])
        try mac.write(inbox + "/a.txt")
        let circle = makeRules()
        circle.settingsChanged()
        pass()
        await circle.check()
        #expect(!circle.isWatching && mac.exists(inbox + "/a.txt"))
        circle.stop()
    }

    @Test func tooManyFilesAreAskedAbout() async throws {
        setRules(named("a", RuleAction(.move, outbox)))
        store.edit { $0.settings.rules.asksFrom = 20 }
        for index in 0..<21 { try mac.write(inbox + "/a\(index)") }
        var asked: [FolderRules.Held] = []
        let tool = makeRules { asked.append($0) }
        tool.settingsChanged()
        pass()
        await tool.check()
        await tool.check()
        #expect(asked == [FolderRules.Held(rule: "a", count: 21)])
        #expect(Files.names(in: inbox).count == 21)
        await tool.allowHeld(try #require(tool.held.keys.first))
        #expect(Files.names(in: outbox).count == 21 && tool.held.isEmpty)
        tool.stop()
    }

    @Test func previewChangesNothing() async throws {
        let rule = FileRule(
            name: "a", conditions: [RuleCondition(.words, text: "total")], actions: [RuleAction(.trash)])
        store.edit { $0.settings.rules.folders = [RuleFolder(path: inbox, rules: [rule])] }
        try mac.write(inbox + "/bill.txt", Data("The Total is 4".utf8))
        try mac.write(inbox + "/b.txt")
        let tool = makeRules()
        tool.settingsChanged()
        #expect(await tool.preview(rule, in: inbox) == ["bill.txt"])
        pass()
        await tool.check()
        #expect(Files.names(in: inbox).count == 2 && !tool.isWatching)
        pass()
        tool.turnOn(rule.id, seen: 1)
        tool.settingsChanged()
        await wait { !tool.isChecking && !tool.diary.isEmpty }
        #expect(Files.names(in: inbox) == ["b.txt"])
        store.edit { $0.settings.rules.isPaused = true }
        tool.settingsChanged()
        #expect(!tool.isWatching)
        tool.stop()
    }

    @Test func macOSWakesIt() async throws {
        setRules(named("a", RuleAction(.move, outbox)))
        clock.now += 120
        let tool = makeRules()
        tool.settingsChanged()
        await wait { !tool.isChecking }
        // Its own pause between two looks is over.
        clock.now += 120
        try mac.write(inbox + "/a.txt")
        await wait { mac.exists(outbox + "/a.txt") }
        #expect(mac.exists(outbox + "/a.txt"))
        tool.stop()
    }

    // MARK: Notch

    private func makeNotch(ring: @escaping () -> Void = {}) -> Notch {
        Notch(
            settings: store, tools: nil, meetings: FakeMeetings(), power: FakePower(),
            folder: mac.data.appending(path: "Notch"), now: { [clock] in clock.now }, showsWindow: false,
            ring: ring)
    }

    @Test func theShelfIsKeptAndEmptied() throws {
        let notch = makeNotch()
        notch.settingsChanged()
        notch.add([URL(filePath: inbox + "/a b")])
        notch.stop()
        let again = makeNotch()
        #expect(again.shelf.items.map(\.path) == [inbox + "/a b"])
        clock.now += 90_000
        again.settingsChanged()
        #expect(again.shelf.items.isEmpty)
        #expect(!mac.exists(mac.data.path(percentEncoded: false) + "/Notch/shelf.json"))
        again.stop()
    }

    @Test func theTimerRingsOnce() {
        var rings = 0
        let notch = makeNotch { rings += 1 }
        notch.settingsChanged()
        notch.startCountdown(minutes: 5)
        #expect(notch.signs == [.timer])
        notch.checkCountdown()
        clock.now += 301
        notch.checkCountdown()
        notch.checkCountdown()
        #expect(rings == 1 && notch.signs.isEmpty)
        notch.stop()
    }

    @Test func theCalendarIsReadOnlyForItsCard() async {
        store.edit { $0.settings.notch.cards = [.timer, .meeting] }
        let meetings = FakeMeetings()
        let notch = Notch(
            settings: store, tools: nil, meetings: meetings, power: FakePower(), folder: mac.data,
            showsWindow: false, ring: {})
        notch.settingsChanged()
        #expect(notch.card == .timer)
        notch.setOpen()
        #expect(meetings.reads == 0)
        notch.card = .meeting
        #expect(meetings.reads == 1 && meetings.asks == 0)
        await notch.askForCalendar()
        #expect(meetings.asks == 1 && notch.meeting != nil)
        notch.close()
        #expect(notch.meeting == nil)
        notch.stop()
    }

    // MARK: Stage Manager

    @Test func anOrdinaryAppOnlyWhileAWindowIsOpenInStageManager() {
        var isStageOn = true
        var policies: [NSApplication.ActivationPolicy] = []
        let presence = StagePresence(isStageOn: { isStageOn }, setPolicy: { policies.append($0) })
        let (first, second) = (NSWindow(), NSWindow())
        presence.opened(first)
        #expect(policies.isEmpty)
        presence.closed(first)
        presence.isEnabled = true
        presence.opened(first)
        presence.opened(first)
        presence.opened(second)
        presence.closed(first)
        #expect(policies == [.regular])
        // Turned off in between: it still goes back.
        isStageOn = false
        presence.closed(second)
        #expect(policies == [.regular, .accessory])
        presence.opened(first)
        #expect(policies.count == 2)
    }

    // MARK: Off means off

    private struct WeakTool { weak var tool: (any Tool)? }

    @Test func onAndOffAHundredTimesLeavesNothing() async throws {
        await CountingTurn.take()
        defer { CountingTurn.give() }
        setRules(named("a", RuleAction(.tell)))
        store.edit { $0.settings.rules.isOn = false }
        let host = ToolHost(
            settings: store,
            make: { [self] id, settings in
                switch id {
                case .archives: makeArchives()
                case .rules: makeRules()
                // With its real windows.
                case .notch:
                    Notch(
                        settings: settings, tools: nil, meetings: FakeMeetings(), power: FakePower(),
                        folder: mac.data.appending(path: "Notch"), ring: {})
                default: fatalError("Not turned on here")
                }
            })
        func turn(_ isOn: Bool) {
            store.edit {
                $0.settings.archives.isOn = isOn
                $0.settings.rules.isOn = isOn
                $0.settings.notch.isOn = isOn
            }
        }
        host.start()
        let windows = NSApplication.shared.windows.count
        var held: [WeakTool] = []
        for _ in 0..<100 {
            turn(true)
            await wait { host.tools.count == 3 }
            held += host.tools.values.map { WeakTool(tool: $0) }
            turn(false)
            await wait { host.tools.isEmpty }
        }
        await wait { held.allSatisfy { $0.tool == nil } }
        #expect(held.count == 300)
        #expect(held.filter { $0.tool != nil }.isEmpty)
        #expect(NSApplication.shared.windows.count < windows + 20)
        host.stop()
    }
}
