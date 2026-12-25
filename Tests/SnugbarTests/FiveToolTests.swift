import AppKit
import Carbon.HIToolbox
import SnugbarCore
import Testing

@testable import Snugbar

@MainActor
@Suite(.serialized)
struct FiveToolTests {
    private final class Clock { var now = Date(timeIntervalSince1970: 1_800_000_000) }
    private final class Flag { var isOn = false }
    /// What was asked of `launchctl`, and the answers.
    private actor Calls {
        var all: [[String]] = []
        var isOff = false
        func answer(_ arguments: [String]) -> String? {
            all.append(arguments)
            switch arguments.first {
            case "disable": isOff = true
            case "enable": isOff = false
            case "print-disabled": return "\t\t\"com.maker.agent\" => \(isOff ? "disabled" : "enabled")\n"
            case "print":
                return arguments[1].hasSuffix("com.maker.agent") && !isOff ? "\tstate = running\n" : nil
            default: break
            }
            return ""
        }
    }

    private let mac = TemporaryMac()
    private let store: ConfigStore
    private var files: FileManager { .default }

    init() { store = ConfigStore(file: mac.data.appending(path: "config.json")) }

    private func wait(until done: () -> Bool) async {
        for _ in 0..<400 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    private func key(_ code: Int, _ characters: String = "", _ modifiers: Shortcut.Modifiers = []) -> KeyFacts
    {
        KeyFacts(keyCode: UInt16(code), modifiers: modifiers, characters: characters)
    }

    // MARK: Removing

    private func makeRemoved() -> RemovedFiles {
        RemovedFiles(file: mac.data.appending(path: "removed.json"), home: mac.home, trash: mac.trash)
    }

    @Test func removedFilesComeBack() async throws {
        let path = mac.home + "/Library/Caches/com.maker.app"
        try mac.write(path + "/a")
        let removed = makeRemoved()
        let mark = try #require(FileMark(path))
        #expect(await removed.remove([(mark, 4)], title: "App").isEmpty)
        #expect(!mac.exists(path))
        // Also known after a restart.
        let again = makeRemoved()
        #expect(again.groups.map(\.title) == ["App"])
        #expect(again.groups.first?.size == 4)
        #expect(await again.putBack(try #require(again.groups.first?.id)))
        #expect(mac.exists(path + "/a"))
        #expect(again.groups.isEmpty)
    }

    @Test func puttingBackNeverReplacesAFile() async throws {
        let path = mac.home + "/Documents/a.txt"
        try mac.write(path)
        let removed = makeRemoved()
        _ = await removed.remove([(try #require(FileMark(path)), 4)], title: "a")
        try mac.write(path, Data("new".utf8))
        #expect(await !removed.putBack(try #require(removed.groups.first?.id)))
        #expect(files.contents(atPath: path) == Data("new".utf8))
        #expect(removed.groups.count == 1)
    }

    @Test func aFileThatChangedIsLeftAlone() async throws {
        let path = mac.home + "/Documents/a.txt"
        try mac.write(path)
        let mark = try #require(FileMark(path))
        try files.removeItem(atPath: path)
        try mac.write(path, Data("another".utf8))
        let failures = await makeRemoved().remove([(mark, 4)], title: "a")
        #expect(failures.map(\.failure) == [.changed])
        #expect(mac.exists(path))
    }

    @Test func aLinkNeverLeadsOutOfTheSafeArea() async throws {
        let secret = mac.home + "/Library/Keychains/login"
        try mac.write(secret)
        // The folder on the way is a link to a protected place.
        try files.createDirectory(atPath: mac.home + "/Documents", withIntermediateDirectories: true)
        try files.createSymbolicLink(
            atPath: mac.home + "/Documents/link", withDestinationPath: mac.home + "/Library/Keychains")
        let throughLink = try #require(FileMark(mac.home + "/Documents/link/login"))
        let outside = mac.base + "/elsewhere/a"
        try mac.write(outside)
        let removed = makeRemoved()
        let failures = await removed.remove(
            [(throughLink, 1), (try #require(FileMark(outside)), 1), (try #require(FileMark(mac.home)), 1)],
            title: "x")
        #expect(failures.map(\.failure) == [.notAllowed, .notAllowed, .notAllowed])
        #expect(mac.exists(secret) && mac.exists(outside))
        #expect(removed.groups.isEmpty)
        // A link itself may go. What it points to stays.
        let link = try #require(FileMark(mac.home + "/Documents/link"))
        #expect(await removed.remove([(link, 0)], title: "link").isEmpty)
        #expect(mac.exists(secret))
    }

    @Test func excludedFoldersWin() async throws {
        let path = mac.home + "/Documents/work/a"
        try mac.write(path)
        let removed = makeRemoved()
        for excluded in [mac.home + "/Documents/work", path, path + "/inside"] {
            let failures = await removed.remove(
                [(try #require(FileMark(path)), 1)], title: "a", except: [excluded])
            #expect(failures.map(\.failure) == [.notAllowed])
        }
        #expect(mac.exists(path))
    }

    @Test func finderMovesWhatMacOSRefuses() async throws {
        let container = mac.home + "/Library/Containers/com.maker.app"
        let daemon = mac.root + "/Library/LaunchDaemons/com.maker.app.plist"
        let secret = mac.home + "/Library/Keychains/login"
        let ofMacOS = mac.root + "/Library/LaunchDaemons/com.apple.app.plist"
        for path in [container + "/a", daemon, secret, ofMacOS] { try mac.write(path) }
        let items = try [container, daemon, secret, ofMacOS].map { (try #require(FileMark($0)), Int64(1)) }
        func make(_ finder: @escaping RemovedFiles.Finder, access: Bool = true) -> RemovedFiles {
            RemovedFiles(
                file: mac.data.appending(path: "removed.json"), home: mac.home, root: mac.root,
                trash: { _ in throw CocoaError(.fileWriteNoPermission) }, finder: finder,
                hasFullAccess: { access })
        }
        // Without Full Disk Access, Finder isn't even asked for the folder of another app.
        let asked = Calls()
        let closedOff = await make(
            { paths in
                _ = await asked.answer(paths)
                return .asked
            }, access: false
        ).remove(items, title: "App")
        #expect(closedOff.map(\.failure) == [.needsFullAccess, .refused, .notAllowed, .notAllowed])
        #expect(await asked.all == [[daemon]])
        // Without the permission everything stays, and it says why.
        let denied = await make { _ in .notAllowed }.remove(items, title: "App")
        #expect(denied.map(\.failure) == [.finderNotAllowed, .finderNotAllowed, .notAllowed, .notAllowed])
        // Asked, but the user closed the password window.
        let closed = await make { _ in .asked }.remove(items, title: "App")
        #expect(closed.map(\.failure) == [.refused, .refused, .notAllowed, .notAllowed])
        #expect(mac.exists(container) && mac.exists(daemon))

        let removed = make(mac.finder)
        #expect(await removed.remove(items, title: "App").map(\.failure) == [.notAllowed, .notAllowed])
        #expect(!mac.exists(container) && !mac.exists(daemon))
        #expect(mac.exists(secret) && mac.exists(ofMacOS))
        // Its new place is known, so it can go back.
        #expect(await removed.putBack(try #require(removed.groups.first?.id)))
        #expect(mac.exists(container + "/a") && mac.exists(daemon))
    }

    @Test func filesOfAppsDeletedEarlierGoToTheTrash() async throws {
        try mac.addApp("Write", "com.maker.write")
        let library = mac.home + "/Library"
        let old = [
            "\(library)/Containers/net.gone.Hand-Mirror", "\(library)/Preferences/net.gone.Hand-Mirror.plist",
            mac.root + "/private/var/db/receipts/net.gone.Hand-Mirror.bom",
        ]
        let kept = [
            "\(library)/Containers/com.maker.write", "\(library)/Containers/com.maker.other",
            "\(library)/Containers/com.known.app", "\(library)/Containers/com.agent.app",
        ]
        try mac.write(old[0] + "/a")
        for path in old.dropFirst() { try mac.write(path) }
        for path in kept { try mac.write(path + "/a") }
        try mac.write(
            "\(library)/LaunchAgents/com.agent.app.plist",
            try PropertyListSerialization.data(
                fromPropertyList: ["Label": "com.agent.app", "Program": "/bin/ls"], format: .xml, options: 0))
        var around = mac.uninstaller()
        around.isKnown = { $0 == "com.known.app" }
        let tool = Uninstaller(settings: store, around: around)
        // Nothing is looked for before the user opens the list.
        tool.look()
        await wait { tool.apps.count == 1 }
        #expect(tool.orphans == nil)
        tool.lookForOrphans()
        await wait { tool.orphans != nil }
        #expect(tool.orphans?.map(\.id) == ["com.maker.other", "net.gone.Hand-Mirror"])
        // Not sure: nothing is chosen for the user.
        tool.open(try #require(tool.orphans?.first))
        await wait { tool.review != nil }
        #expect(tool.review?.files.isEmpty == false && tool.review?.chosen.isEmpty == true)
        tool.keepFiles()
        tool.open(try #require(tool.orphans?.last))
        await wait { tool.review != nil }
        #expect(tool.review?.isOld == true && tool.review?.isInstalled == false)
        #expect(tool.review?.chosen == Set(old))
        await tool.removeChosen()
        for path in old { #expect(!mac.exists(path)) }
        for path in kept { #expect(mac.exists(path)) }
        await wait { tool.orphans?.count == 1 }
        #expect(tool.orphans?.map(\.id) == ["com.maker.other"])
        tool.stop()
    }

    @Test func severalDeletedAppsGoTogether() async throws {
        try mac.addApp("Write", "com.maker.write")
        let library = mac.home + "/Library"
        let receipt = mac.root + "/private/var/db/receipts/net.one.First.bom"
        for path in [
            "Containers/net.one.First", "Containers/org.two.Second", "Containers/com.maker.other",
            "Application Support/First", "Containers/com.maker.write",
        ] { try mac.write("\(library)/\(path)/a") }
        try mac.write(receipt)
        var around = mac.uninstaller()
        let asked = Calls()
        around.finder = { [finder = mac.finder] paths in
            _ = await asked.answer(paths)
            return await finder(paths)
        }
        let tool = Uninstaller(settings: store, around: around)
        tool.lookForOrphans()
        await wait { tool.orphans != nil }
        #expect(tool.orphans?.count == 3)
        // Nothing is chosen at first, and then there is nothing to ask.
        #expect(tool.chosenOrphans.isEmpty)
        await tool.prepareBatch()
        #expect(tool.batch == nil)
        tool.choose(orphans: ["net.one.First", "org.two.Second", "com.maker.other"], true)
        tool.choose(orphans: ["com.maker.other"], false)
        await tool.prepareBatch()
        let batch = try #require(tool.batch)
        // The folder that only has the name isn't taken.
        #expect(batch.files.count == 3 && batch.apps.count == 2 && !batch.hasUnsure)
        #expect(mac.exists(receipt))
        tool.cancelBatch()
        #expect(tool.batch == nil && mac.exists("\(library)/Containers/net.one.First"))
        await tool.remove(batch)
        #expect(tool.outcome == .removed(3, batch.size))
        #expect(await asked.all == [[receipt]])
        for path in ["Containers/net.one.First", "Containers/org.two.Second"] {
            #expect(!mac.exists("\(library)/\(path)"))
        }
        for path in ["Containers/com.maker.other", "Application Support/First", "Containers/com.maker.write"]
        {
            #expect(mac.exists("\(library)/\(path)"))
        }
        #expect(tool.chosenOrphans.isEmpty)
        // One line to put all of it back.
        #expect(tool.removed.groups.map(\.title) == [Strings.deletedApps(2)])
        await wait { tool.orphans?.count == 1 }
        await tool.putBack(try #require(tool.removed.groups.first?.id))
        #expect(mac.exists("\(library)/Containers/org.two.Second/a") && mac.exists(receipt))
        tool.stop()
    }

    @Test func theWindowOfTheUserStaysOpen() async throws {
        try mac.addApp("Draw", "com.maker.draw")
        try mac.addApp("Write", "com.maker.write")
        for name in ["draw", "write"] { try mac.write(mac.home + "/Library/Caches/com.maker.\(name)/a") }
        var (opened, closed) = (0, 0)
        var around = mac.uninstaller()
        around.offer = nil
        let tool = Uninstaller(
            settings: store, around: around, openWindow: { opened += 1 }, closeWindow: { closed += 1 })
        tool.settingsChanged()
        await wait { tool.apps.count == 2 }
        // Chosen by the user: Cancel and removing go back to the list of apps.
        tool.open(tool.apps[0])
        await wait { tool.review != nil }
        #expect(tool.review?.isInstalled == true)
        tool.keepFiles()
        #expect(tool.review == nil && closed == 0)
        // Deleted in Finder: the window is only a question.
        try files.removeItem(atPath: mac.apps + "/Write.app")
        tool.look()
        await wait { opened == 1 }
        #expect(tool.review?.isInstalled == false)
        tool.keepFiles()
        #expect(closed == 1)
        tool.windowClosed()
        #expect(tool.review == nil)
        #expect(mac.exists(mac.home + "/Library/Caches/com.maker.write/a"))
        tool.stop()
    }

    @Test func closedFoldersAreOfferedAgainAfterARestart() async throws {
        try mac.addApp("Draw", "com.maker.draw")
        try mac.write(mac.home + "/Library/Containers/com.maker.draw/a")
        var offered = 0
        var around = mac.uninstaller()
        around.hasFullAccess = { false }
        around.offer = { _, _, _ in offered += 1 }
        let tool = Uninstaller(settings: store, around: around)
        tool.settingsChanged()
        await wait { tool.apps.count == 1 }
        try files.removeItem(atPath: mac.apps + "/Draw.app")
        tool.look()
        await wait { offered == 1 }
        tool.stop()
        // Snugbar was reopened and may look everywhere now.
        around.hasFullAccess = { true }
        let next = Uninstaller(settings: store, around: around)
        next.settingsChanged()
        await wait { offered == 2 }
        #expect(offered == 2)
        next.stop()
        // Nothing holds it back any more, so it isn't asked a third time.
        let last = Uninstaller(settings: store, around: around)
        #expect(last.apps.isEmpty)
        last.stop()
    }

    // MARK: Show keys

    private func makeKeys(
        _ tap: FakeKeyTap, clock: Clock = Clock(), secret: Flag = Flag()
    ) -> ShowKeys {
        ShowKeys(
            settings: store, tap: tap, readsSecret: { secret.isOn }, now: { clock.now }, showsWindow: false)
    }

    @Test func typedTextIsNotShownByDefault() throws {
        let tap = FakeKeyTap()
        let keys = makeKeys(tap)
        #expect(tap.onKey == nil)
        try keys.run(.toggleKeys)
        tap.onKey?(key(kVK_ANSI_A, "a"))
        tap.onKey?(key(kVK_ANSI_Q, "@", .option))
        tap.onKey?(key(kVK_Space, " "))
        tap.onKey?(key(kVK_Return, "\r"))
        #expect(keys.stream.captions.isEmpty)
        tap.onKey?(key(kVK_Return, "\r", .command))
        #expect(keys.stream.captions.map(\.label) == ["⌘↩"])
        store.edit { $0.settings.keys.showsAll = true }
        tap.onKey?(key(kVK_ANSI_A, "h"))
        tap.onKey?(key(kVK_ANSI_Q, "i"))
        tap.onKey?(key(kVK_Space, " "))
        tap.onKey?(key(kVK_ANSI_Q, "@", .option))
        tap.onKey?(key(kVK_F5, "\u{F708}"))
        #expect(keys.stream.captions.map(\.label) == ["⌘↩", "hi @", "F5"])
        try keys.run(.toggleKeys)
        #expect(tap.onKey == nil)
        #expect(keys.stream.captions.isEmpty)
    }

    @Test func aPasswordFieldShowsNothing() {
        let tap = FakeKeyTap()
        let secret = Flag()
        let keys = makeKeys(tap, secret: secret)
        store.edit { $0.settings.keys.showsAll = true }
        keys.toggle()
        secret.isOn = true
        tap.onKey?(key(kVK_ANSI_A, "a"))
        tap.onKey?(key(kVK_ANSI_C, "c", .command))
        keys.look()
        #expect(keys.isSecret)
        #expect(keys.stream.captions.isEmpty)
        secret.isOn = false
        keys.look()
        #expect(!keys.isSecret)
        keys.stop()
    }

    @Test func itAlwaysEndsByItself() {
        let tap = FakeKeyTap()
        let clock = Clock()
        let keys = makeKeys(tap, clock: clock)
        keys.toggle()
        clock.now += 3599
        keys.look()
        #expect(keys.isShowing)
        clock.now += 1
        keys.look()
        #expect(!keys.isActive && tap.onKey == nil)
        keys.toggle()
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
        #expect(!keys.isActive && tap.onKey == nil)
        // A new start of Snugbar never goes on with it.
        #expect(!makeKeys(tap).isActive)
    }

    @Test func aRefusalIsShown() {
        let tap = FakeKeyTap()
        tap.isAllowed = false
        let keys = makeKeys(tap)
        #expect(throws: ActionFailure.keysRefused) { try keys.run(.toggleKeys) }
        #expect(!keys.isActive)
        #expect(keys.problem == .refused)
    }

    @Test func aRecordingHoldsOnlyWhatWasChosen() throws {
        let tap = FakeKeyTap()
        let clock = Clock()
        let secret = Flag()
        let keys = makeKeys(tap, clock: clock, secret: secret)
        keys.startRecording()
        #expect(keys.problem == .noFolder && !keys.isRecording)
        store.edit { $0.settings.keys.folder = mac.home }
        for _ in 0..<2 {
            keys.startRecording()
            #expect(keys.isRecording && !keys.isShowing)
            tap.onKey?(key(kVK_ANSI_A, "a"))
            for _ in 0..<2 { tap.onKey?(key(kVK_Return, "", .command)) }
            secret.isOn = true
            keys.look()
            tap.onKey?(key(kVK_Return, "", .control))
            secret.isOn = false
            keys.look()
            keys.stopRecording()
        }
        #expect(tap.onKey == nil)
        let url = KeyFile.url(in: mac.home)
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        let once = [Strings.keysFileStart, "⌘↩ ×2", Strings.keysFileSecret, Strings.keysFileEnd]
        #expect(lines.count == 9)
        #expect(zip(lines.dropFirst(), once + once).allSatisfy { $0.hasSuffix("  " + $1) })
        let rights = try files.attributesOfItem(atPath: url.path(percentEncoded: false))[.posixPermissions]
        #expect(rights as? Int == 0o600)
        #expect(KeyFile.delete(in: mac.home))
        #expect(!files.fileExists(atPath: url.path(percentEncoded: false)))
    }

    @Test func recordingNeverTouchesAnotherFile() throws {
        let path = KeyFile.url(in: mac.home).path(percentEncoded: false)
        try mac.write(path, Data("My own notes about keys".utf8))
        #expect(throws: KeyFile.Failure.notOurs) { try KeyFile(folder: mac.home) }
        #expect(!KeyFile.delete(in: mac.home))
        #expect(files.contents(atPath: path) == Data("My own notes about keys".utf8))
        try files.removeItem(atPath: path)
        try mac.write(mac.home + "/target")
        try files.createSymbolicLink(atPath: path, withDestinationPath: mac.home + "/target")
        #expect(throws: KeyFile.Failure.notWritable) { try KeyFile(folder: mac.home) }
        #expect(files.contents(atPath: mac.home + "/target") == Data("text".utf8))
    }

    @Test func aFullFileEndsTheRecording() throws {
        let file = try KeyFile(folder: mac.home, largest: 100)
        #expect(throws: KeyFile.Failure.full) {
            for _ in 0..<10 { try file.add("⌘C", at: .now) }
        }
        #expect(throws: KeyFile.Failure.full) { try KeyFile(folder: mac.home, largest: 20) }
    }

    @Test func keysOfAnotherProgramAreIgnored() throws {
        // A test's own events carry its process, as those of a password manager would.
        let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true))
        event.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
        #expect(KeyFacts(event) != nil)
        event.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        #expect(KeyFacts(event) == nil)
        event.setIntegerValueField(.keyboardEventAutorepeat, value: 0)
        event.setIntegerValueField(.eventSourceUnixProcessID, value: 4242)
        #expect(KeyFacts(event) == nil)
    }

    // MARK: Uninstaller

    @Test func anAppGoesWithItsFilesAndComesBack() async throws {
        try mac.addApp("Draw", "com.maker.draw")
        try mac.addApp("Write", "com.maker.write")
        let library = mac.home + "/Library"
        let own = [
            "\(library)/Preferences/com.maker.draw.plist", "\(library)/Caches/com.maker.draw/a",
            "\(library)/LaunchAgents/com.maker.draw.helper.plist",
        ]
        let foreign = [
            "\(library)/Preferences/com.maker.write.plist", "\(library)/Application Support/Maker/a",
            "\(library)/Application Support/Draw/a", "\(library)/Caches/Drawing/a",
        ]
        for path in own + foreign { try mac.write(path) }
        try mac.write(
            own[2],
            try PropertyListSerialization.data(
                fromPropertyList: ["Label": "com.maker.draw.helper"], format: .xml, options: 0))
        try mac.write(mac.root + "/Library/LaunchDaemons/com.maker.draw.plist")
        let calls = Calls()
        var around = mac.uninstaller()
        around.launchctl = Launchctl { await calls.answer($0) }
        let tool = Uninstaller(settings: store, around: around)
        tool.look()
        await wait { tool.apps.count == 2 }
        #expect(tool.apps.map(\.name) == ["Draw", "Write"])
        tool.open(try #require(tool.apps.first))
        await wait { tool.review != nil }
        let review = try #require(tool.review)
        #expect(
            review.files.filter { $0.certainty == .shared }.map(\.id) == [
                "\(library)/Application Support/Maker"
            ])
        #expect(
            review.files.filter { $0.certainty == .probable }.map(\.id)
                == ["\(library)/Application Support/Draw"])
        #expect(review.chosen.count == 5)
        #expect(!review.chosen.contains { $0.contains("write") })
        await tool.removeChosen()
        #expect(tool.outcome == .removed(5, review.size))
        #expect(!mac.exists(mac.root + "/Library/LaunchDaemons/com.maker.draw.plist"))
        for path in own { #expect(!mac.exists(path)) }
        for path in foreign { #expect(mac.exists(path)) }
        #expect(await calls.all == [["bootout", "\(Launchctl.userDomain)/com.maker.draw.helper"]])
        await tool.putBack(try #require(tool.removed.groups.first?.id))
        #expect(mac.exists("\(mac.apps)/Draw.app/Contents/Info.plist"))
        for path in own { #expect(mac.exists(path)) }
        tool.stop()
    }

    @Test func anOpenAppIsNotRemoved() async throws {
        try mac.addApp("Draw", "com.maker.draw")
        var around = mac.uninstaller()
        around.quit = { _ in false }
        let tool = Uninstaller(settings: store, around: around)
        #expect(tool.open(path: mac.apps + "/Draw.app"))
        await wait { tool.review != nil }
        await tool.removeChosen()
        #expect(tool.outcome == .stillRunning("Draw"))
        #expect(mac.exists(mac.apps + "/Draw.app"))
        #expect(!tool.open(path: "/System/Applications/Calculator.app"))
        #expect(!tool.open(path: mac.home))
        tool.stop()
    }

    @Test func onlyADeletedAppIsOffered() async throws {
        for name in ["Draw", "Write", "Clean"] {
            try mac.addApp(name, "com.maker.\(name.lowercased())")
            if name != "Clean" {
                try mac.write("\(mac.home)/Library/Caches/com.maker.\(name.lowercased())/a")
            }
        }
        var offered: [String] = []
        var around = mac.uninstaller()
        around.offer = { app, count, _ in offered.append("\(app.name) \(count)") }
        let tool = Uninstaller(settings: store, around: around)
        tool.settingsChanged()
        await wait { tool.apps.count == 3 }
        // An update: gone and back again. An app without files: nothing to ask.
        for name in ["Draw", "Write", "Clean"] { try files.removeItem(atPath: "\(mac.apps)/\(name).app") }
        tool.look()
        await wait { tool.apps.isEmpty }
        try mac.addApp("Write", "com.maker.write")
        tool.look()
        await wait { !offered.isEmpty }
        try? await Task.sleep(for: .milliseconds(200))
        #expect(offered == ["Draw 1"])
        tool.stop()
        // Deleted while Snugbar was not running.
        try files.removeItem(atPath: mac.apps + "/Write.app")
        let next = Uninstaller(settings: store, around: around)
        next.settingsChanged()
        await wait { offered.count == 2 }
        #expect(offered == ["Draw 1", "Write 1"])
        next.stop()
        next.forget()
        #expect(!files.fileExists(atPath: mac.data.path(percentEncoded: false)))
    }

    /// As in AppCleaner: the question comes at once, not after the wait that is meant for updates.
    @Test func anAppInTheTrashIsOfferedAtOnce() async throws {
        for name in ["Draw", "Write", "Clean"] {
            try mac.addApp(name, "com.maker.\(name.lowercased())")
            try mac.write("\(mac.home)/Library/Caches/com.maker.\(name.lowercased())/a")
        }
        let bin = mac.root + "/.Trash"
        try files.createDirectory(atPath: bin, withIntermediateDirectories: true)
        var offered: [String] = []
        var around = mac.uninstaller()
        around.patience = .seconds(600)
        around.trashPatience = .milliseconds(300)
        around.offer = { app, _, _ in offered.append(app.name) }
        let tool = Uninstaller(settings: store, around: around)
        tool.settingsChanged()
        await wait { tool.apps.count == 3 }
        try files.moveItem(atPath: mac.apps + "/Draw.app", toPath: bin + "/Draw.app")
        // An update puts the old version in the Trash and the new one in its place.
        try files.moveItem(atPath: mac.apps + "/Write.app", toPath: bin + "/Write.app")
        try mac.addApp("Write", "com.maker.write")
        // Deleted for good, as an updater does: this one waits.
        try files.removeItem(atPath: mac.apps + "/Clean.app")
        // Nobody calls `look` here: the folder has to wake the tool.
        await wait { !offered.isEmpty }
        try? await Task.sleep(for: .milliseconds(500))
        #expect(offered == ["Draw"])
        tool.stop()
    }

    @Test func aFileIsFoundAgainAfterItMoved() throws {
        try mac.write(mac.home + "/a")
        let place = try #require(FilePlace(mac.home + "/a"))
        try files.moveItem(atPath: mac.home + "/a", toPath: mac.home + "/b")
        #expect(place.path?.hasSuffix("/b") == true)
        try files.removeItem(atPath: mac.home + "/b")
        #expect(place.path == nil)
        #expect(FilePlace(mac.home + "/a") == nil)
        #expect(Files.isInTrash("/Users/x/.Trash/A.app") && Files.isInTrash("/Volumes/D/.Trashes/501/A.app"))
        #expect(!Files.isInTrash("/Applications/Trash.app"))
    }

    /// Only with a program that this test started.
    @Test func onlyTheChosenProgramEnds() async throws {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sleep")
        process.arguments = ["30"]
        let end = ProcessEnd(of: process)
        try process.run()
        let id = process.processIdentifier
        let start = try #require(ProgramEnd.startOf(id))
        // The number belongs to another program by now.
        #expect(ProgramEnd.end(id, started: start + 1, byForce: true))
        #expect(process.isRunning)
        #expect(ProgramEnd.end(id, started: start, byForce: false))
        await end.wait()
        #expect(process.terminationReason == .uncaughtSignal && process.terminationStatus == SIGTERM)
        #expect(ProgramEnd.startOf(1) == nil)
        #expect(!ProgramEnd.isAllowed(BusyApp(id: getpid(), name: "Snugbar", load: 1)))
        #expect(!ProgramEnd.isAllowed(BusyApp(id: 400, name: "loginwindow", load: 1)))
        #expect(ProgramEnd.isAllowed(BusyApp(id: 400, name: "Xcode", load: 1)))
    }

    @Test func theFolderWatcherWakesUp() async throws {
        let watcher = FolderWatcher()
        let flag = Flag()
        watcher.start([URL(filePath: mac.apps)]) { flag.isOn = true }
        try? await Task.sleep(for: .milliseconds(300))
        try mac.addApp("Draw", "com.maker.draw")
        for _ in 0..<100 where !flag.isOn { try? await Task.sleep(for: .milliseconds(50)) }
        #expect(flag.isOn)
        watcher.stop()
    }

    // MARK: Cleaner

    private func options(_ edit: (inout CleanerSettings) -> Void = { _ in }) -> CleanOptions {
        var settings = CleanerSettings()
        settings.kinds = Set(CleanKind.allCases)
        settings.projectFolders = [mac.home + "/code"]
        edit(&settings)
        var options = CleanOptions(settings)
        options.home = mac.home
        options.smallest = 1
        options.largeFrom = 100_000
        return options
    }

    private func fillHome() throws {
        let library = mac.home + "/Library"
        let old = mac.home + "/Downloads/old.dmg"
        for path in [
            "\(library)/Caches/com.maker.draw/a", "\(library)/Caches/com.apple.Safari/a",
            "\(library)/Caches/Google/Chrome/a", "\(library)/Caches/Homebrew/a", "\(library)/Logs/Draw/a.log",
            "\(library)/Logs/DiagnosticReports/a.ips", "\(mac.home)/.npm/_cacache/a",
            "\(library)/Developer/Xcode/DerivedData/App-abc/a", "\(mac.home)/code/web/package.json",
            "\(mac.home)/code/web/node_modules/lib/package.json",
            "\(mac.home)/code/web/node_modules/lib/node_modules/x/a", "\(mac.home)/code/plain/build/a",
            "\(mac.home)/code/rust/Cargo.toml", "\(mac.home)/code/rust/target/a", old,
            "\(mac.home)/Downloads/new.dmg", "\(library)/Keychains/a",
        ] { try mac.write(path) }
        let large = Data(count: 200_000)
        try mac.write(mac.home + "/Movies/film.mov", large)
        try mac.write(mac.home + "/direct.mov", large)
        try mac.write(mac.home + "/Pictures/Photos.photoslibrary/originals/a.mov", large)
        try files.createSymbolicLink(
            atPath: mac.home + "/Movies/link.mov", withDestinationPath: mac.home + "/Movies/film.mov")
    }

    private var expected: Set<String> {
        let library = mac.home + "/Library"
        return [
            "\(library)/Caches/com.maker.draw", "\(library)/Caches/Google/Chrome",
            "\(library)/Caches/Homebrew",
            "\(library)/Logs/Draw", "\(library)/Logs/DiagnosticReports/a.ips", "\(mac.home)/.npm/_cacache",
            "\(library)/Developer/Xcode/DerivedData/App-abc", "\(mac.home)/code/web/node_modules",
            "\(mac.home)/code/rust/target", "\(mac.home)/Movies/film.mov",
        ]
    }

    @Test func theScanFindsExactlyWhatItShould() throws {
        try fillHome()
        var found: [CleanFound] = []
        CleanScan(options: options()) { found.append($0) }.run()
        #expect(Set(found.map(\.id)) == expected)
        #expect(found.count == expected.count)
        #expect(found.allSatisfy { $0.size > 0 })
        // Files made a moment ago count as old only when the limit lies ahead.
        var later = options()
        later.kinds = [.oldDownloads]
        later.oldBefore = .now + 3600
        found = []
        CleanScan(options: later) { found.append($0) }.run()
        #expect(Set(found.map(\.name)) == ["old.dmg", "new.dmg"])
        found = []
        CleanScan(options: options { $0.excluded = [mac.home + "/code/web", mac.home + "/Library"] }) {
            found.append($0)
        }.run()
        #expect(
            Set(found.map(\.id)) == [
                mac.home + "/.npm/_cacache", mac.home + "/code/rust/target", mac.home + "/Movies/film.mov",
            ])
    }

    /// The program that `swift build` made, beside the tests.
    private var program: URL {
        Bundle(for: FakeScanner.self).bundleURL.deletingLastPathComponent().appending(path: "Snugbar")
    }

    @Test func theScanRunsAsItsOwnProcess() async throws {
        try fillHome()
        let scanner = ScanProcess(program: program)
        var found: Set<String> = []
        #expect(await scanner.scan(options()) { found.insert($0.id) })
        #expect(found == expected)
        #expect(await !ScanProcess(program: URL(filePath: "/nothing")).scan(options()) { _ in })
        let stopped = Task { await scanner.scan(options()) { _ in } }
        await Task.yield()
        scanner.stop()
        #expect(await !stopped.value)
    }

    @Test func nothingIsChosenBeforeTheFirstLook() async throws {
        let cache = mac.home + "/Library/Caches/com.maker.draw"
        let build = mac.home + "/code/web/node_modules"
        for path in [cache, build] { try mac.write(path + "/a") }
        let scanner = FakeScanner()
        scanner.items = try [(cache, CleanKind.appCaches), (build, .projectBuilds)].map { path, kind in
            CleanFound(
                mark: try #require(FileMark(path)), kind: kind, name: path, size: 5, changed: .now, owner: nil
            )
        }
        let cleaner = Cleaner(
            settings: store, scanner: scanner, folder: mac.data, home: mac.home, trash: mac.trash,
            readsFree: { 1 }, remind: { _ in })
        await cleaner.scan()
        #expect(cleaner.found.count == 2 && cleaner.chosen.isEmpty)
        await cleaner.removeChosen()
        #expect(mac.exists(cache))
        await cleaner.scan()
        #expect(cleaner.chosen == [cache])
        await cleaner.removeChosen()
        #expect(cleaner.outcome == .moved(5))
        #expect(!mac.exists(cache) && mac.exists(build))
        #expect(cleaner.found.map(\.id) == [build])
        await cleaner.putBack(try #require(cleaner.removed.groups.first?.id))
        #expect(mac.exists(cache + "/a"))
        // An app that is open keeps its cache.
        let own = Bundle.main.bundleIdentifier ?? "com.apple.finder"
        scanner.items = [
            CleanFound(
                mark: try #require(FileMark(cache)), kind: .appCaches, name: "x", size: 5, changed: .now,
                owner: "com.apple.finder")
        ]
        await cleaner.scan()
        #expect(cleaner.chosen.isEmpty, "\(own)")
        scanner.isComplete = false
        await cleaner.scan()
        #expect(cleaner.state == .failed)
        cleaner.stop()
        #expect(scanner.isStopped)
    }

    @Test func theReminderComesOnce() async {
        nonisolated(unsafe) var free: Int64 = 5_000_000_000
        var reminders = 0
        let cleaner = Cleaner(
            settings: store, scanner: FakeScanner(), folder: mac.data, home: mac.home, trash: mac.trash,
            readsFree: { free }, remind: { _ in reminders += 1 })
        cleaner.settingsChanged()
        await wait { reminders == 1 }
        cleaner.checkSpace()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(reminders == 1)
        free = 90_000_000_000
        cleaner.checkSpace()
        await wait { cleaner.free == free }
        free = 1
        cleaner.checkSpace()
        await wait { reminders == 2 }
        #expect(reminders == 2)
        cleaner.stop()
    }

    // MARK: Stats

    @Test func theRealNumbersMakeSense() async throws {
        let reader = StatsReader()
        let first = reader.sample()
        _ = await reader.busiest()
        var sum = 0.0
        let end = Date.now + 0.3
        while Date.now < end { sum += sin(sum + 1) }
        let second = reader.sample()
        let before = try #require(first.ticks)
        let load = try #require(second.ticks?.load(since: before))
        #expect((0...1).contains(load))
        #expect((0.05...1).contains(try #require(second.memory)))
        #expect(second.network.speed(since: first.network, seconds: 0.3) != nil)
        let busiest = await reader.busiest()
        #expect(!busiest.isEmpty && busiest.count <= 5)
        #expect(busiest == busiest.sorted { $0.load > $1.load })
        #expect(busiest.allSatisfy { !$0.name.isEmpty && $0.load < 64 })
        #expect(try #require(Files.freeSpace) > 0)
    }

    @Test func readingStopsWhenNobodyLooks() {
        let power = FakePower()
        let stats = Stats(
            settings: store, reader: FakeStats(), power: power, readsFree: { 1 }, showsItem: false,
            say: { _ in })
        stats.settingsChanged()
        #expect(stats.isReading)
        let center = NSWorkspace.shared.notificationCenter
        center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        #expect(!stats.isReading)
        center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        #expect(stats.isReading)
        store.edit { $0.settings.stats.shown = [] }
        stats.settingsChanged()
        #expect(!stats.isReading)
        stats.setOpen(true)
        #expect(stats.isReading)
        stats.setOpen(false)
        #expect(!stats.isReading)
        stats.stop()
        #expect(power.onChange == nil)
    }

    @Test func theMenuBarNumbersKeepTheirWidth() {
        let stats = Stats(
            settings: store, reader: FakeStats(), power: FakePower(), readsFree: { 1 }, showsItem: false)
        for look in StatsSettings.Look.allCases {
            var widths: Set<CGFloat> = []
            for _ in 0..<30 {
                widths.insert(
                    StatPart.image(StatKind.allCases.map { StatPart($0, stats: stats) }, look: look).size
                        .width)
                stats.look()
            }
            #expect(widths.count == 1)
        }
        stats.stop()
    }

    // MARK: Background items

    /// Waiting for a command once hung for good after a few dozen of them.
    @Test func manyCommandsAllEnd() async {
        let echo = URL(filePath: "/bin/echo")
        let answers = await withTaskGroup(of: String?.self) { group in
            for lane in 0..<4 {
                group.addTask {
                    var last: String?
                    for round in 0..<60 {
                        last = await CommandTool.run(echo, ["\(lane)-\(round)"], timeout: .seconds(10))
                        guard last == "\(lane)-\(round)\n" else { return nil }
                    }
                    return last
                }
            }
            var all: [String?] = []
            for await answer in group { all.append(answer) }
            return all
        }
        #expect(Set(answers) == ["0-59\n", "1-59\n", "2-59\n", "3-59\n"])
        #expect(await CommandTool.run(URL(filePath: "/usr/bin/false"), [], timeout: nil) == nil)
        #expect(await CommandTool.run(URL(filePath: "/bin/sleep"), ["5"], timeout: .milliseconds(50)) == nil)
    }

    private func job(_ label: String, _ program: String) throws -> Data {
        try PropertyListSerialization.data(
            fromPropertyList: ["Label": label, "ProgramArguments": [program]], format: .xml, options: 0)
    }

    @Test func backgroundItemsAreListedAndSwitched() async throws {
        let agents = mac.home + "/Library/LaunchAgents"
        try mac.write(agents + "/com.maker.agent.plist", job("com.maker.agent", "/bin/sleep"))
        try mac.write(agents + "/com.gone.agent.plist", job("com.gone.agent", "/nothing/here"))
        try mac.write(agents + "/empty.plist", Data())
        try mac.write(agents + "/notes.txt")
        try mac.write(mac.root + "/Library/LaunchDaemons/com.apple.x.plist", job("com.apple.x", "/bin/ls"))
        let calls = Calls()
        var around = mac.background()
        around.launchctl = Launchctl { await calls.answer($0) }
        let tool = BackgroundItems(settings: store, around: around)
        await tool.refresh()
        #expect(tool.items.count == 4 && tool.shown.count == 3)
        // Broken ones first.
        #expect(Set(tool.items.prefix(2).map(\.status)) == [.programMissing, .damaged])
        let item = try #require(tool.items.first { $0.job?.label == "com.maker.agent" })
        #expect(item.status == .running && item.canSwitch && !item.canRemove)
        #expect(item.name == "maker agent")
        await tool.setOn(item, false)
        #expect(tool.problem == nil)
        #expect(tool.items.first { $0.id == item.id }?.status == .off)
        let name = "\(Launchctl.userDomain)/com.maker.agent"
        let asked = await calls.all
        #expect(asked.contains(["disable", name]) && asked.contains(["bootout", name]))
        await tool.setOn(try #require(tool.items.first { $0.id == item.id }), true)
        #expect(tool.items.first { $0.id == item.id }?.status == .running)
        #expect(await calls.all.contains(["bootstrap", Launchctl.userDomain, item.path]))
        // One that works is never removed, a leftover only to the Trash.
        await tool.remove(item)
        #expect(mac.exists(item.path))
        let gone = try #require(tool.items.first { $0.status == .programMissing })
        await tool.remove(gone)
        #expect(!mac.exists(gone.path) && tool.items.count == 3)
        await tool.putBack(try #require(tool.removed.groups.first?.id))
        #expect(mac.exists(gone.path) && tool.items.count == 4)
        tool.stop()
    }

    @Test func aRefusedSwitchIsShown() async throws {
        try mac.write(
            mac.home + "/Library/LaunchAgents/com.maker.agent.plist", job("com.maker.agent", "/bin/sleep"))
        var around = mac.background()
        around.launchctl = Launchctl { $0.first == "print" ? "\tstate = running\n" : nil }
        let tool = BackgroundItems(settings: store, around: around)
        await tool.refresh()
        await tool.setOn(try #require(tool.items.first), false)
        #expect(tool.problem == .notSwitched("maker agent"))
        tool.stop()
    }

    @Test func onlyNewItemsAreTold() async throws {
        let agents = mac.home + "/Library/LaunchAgents"
        try mac.write(agents + "/com.maker.one.plist", job("com.maker.one", "/bin/ls"))
        var told: [[String]] = []
        var around = mac.background()
        around.tell = { told.append($0) }
        let known = mac.data.appending(path: "known.json").path(percentEncoded: false)
        let first = BackgroundItems(settings: store, around: around)
        first.settingsChanged()
        await wait { files.fileExists(atPath: known) }
        first.stop()
        #expect(told.isEmpty)
        for name in ["com.maker.two", "com.apple.three"] {
            try mac.write("\(agents)/\(name).plist", job(name, "/bin/ls"))
        }
        let second = BackgroundItems(settings: store, around: around)
        second.settingsChanged()
        await wait { !told.isEmpty }
        #expect(told == [["maker two"]])
        await second.refresh()
        #expect(second.items.filter(\.isNew).map(\.name) == ["maker two"])
        second.stop()
    }

    // MARK: Off means off

    private struct WeakTool { weak var tool: (any Tool)? }

    /// With the real listeners, but in folders of our own.
    @Test func onAndOffAHundredTimesLeavesNothing() async {
        await CountingTurn.take()
        defer { CountingTurn.give() }
        let five: Set<ToolID> = [.keys, .uninstaller, .cleaner, .stats, .background]
        let host = ToolHost(
            settings: store,
            make: { [mac] id, settings in
                switch id {
                case .keys: ShowKeys(settings: settings, tap: FakeKeyTap(), showsWindow: false)
                case .uninstaller: Uninstaller(settings: settings, around: mac.uninstaller())
                case .cleaner:
                    Cleaner(
                        settings: settings, folder: mac.data.appending(path: "Cleaner"), home: mac.home,
                        trash: mac.trash, remind: { _ in })
                case .stats: Stats(settings: settings, say: { _ in })
                case .background: BackgroundItems(settings: settings, around: mac.background())
                default: fatalError("Not turned on here")
                }
            })
        func turn(_ isOn: Bool) {
            store.edit {
                $0.settings.keys.isOn = isOn
                $0.settings.uninstaller.isOn = isOn
                $0.settings.cleaner.isOn = isOn
                $0.settings.stats.isOn = isOn
                $0.settings.background.isOn = isOn
            }
        }
        host.start()
        let windows = NSApplication.shared.windows.count
        var held: [WeakTool] = []
        for _ in 0..<100 {
            turn(true)
            await wait { host.tools.count == five.count }
            #expect(Set(host.tools.keys) == five)
            host.keys?.toggle()
            held += host.tools.values.map { WeakTool(tool: $0) }
            turn(false)
            await wait { host.tools.isEmpty }
        }
        // Work that was already on its way ends first.
        await wait { held.allSatisfy { $0.tool == nil } }
        #expect(held.count == 500)
        #expect(held.filter { $0.tool != nil }.isEmpty)
        // Other suites open a few windows at the same time. A leak would leave one for each of the 100 rounds.
        #expect(NSApplication.shared.windows.count < windows + 20)
        host.stop()
    }
}
