import Foundation
import SnugbarCore
import Testing

@testable import Snugbar

@MainActor
@Suite(.serialized)
struct UpdateTests {
    private let mac = TemporaryMac()

    /// A small signed app. Without a certificate it is only the same as an exact copy of itself.
    private func app(_ folder: String, id: String = "test.update", text: String = "one") async throws -> URL {
        let path = mac.home + "/\(folder)/Test.app"
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": id, "CFBundleExecutable": "Test"], format: .xml,
            options: 0)
        try mac.write(path + "/Contents/Info.plist", info)
        try mac.write(path + "/Contents/MacOS/Test", Data("#!/bin/sh\n# \(text)\n".utf8))
        chmod(path + "/Contents/MacOS/Test", 0o755)
        let sign = Process()
        sign.executableURL = URL(filePath: "/usr/bin/codesign")
        sign.arguments = ["-s", "-", "-f", path]
        sign.standardError = FileHandle.nullDevice
        let end = ProcessEnd(of: sign)
        try sign.run()
        _ = await end.wait()
        return URL(filePath: path)
    }

    @Test func onlyTheSameMakerMayReplace() async throws {
        let old = try await app("Applications")
        let same = try await app("New")
        #expect(throws: Never.self) { try AppUpdate(new: same, old: old).check() }
        #expect(throws: UpdateFailure.isSame) { try AppUpdate(new: old, old: old).check() }
        // Another program, another app, and one that was changed after signing.
        let other = try await app("Other", text: "two")
        #expect(throws: UpdateFailure.notOurs) { try AppUpdate(new: other, old: old).check() }
        let stranger = try await app("Stranger", id: "test.other")
        #expect(throws: UpdateFailure.notSnugbar) { try AppUpdate(new: stranger, old: old).check() }
        try mac.write(same.path + "/Contents/Resources/added")
        #expect(throws: UpdateFailure.notOurs) { try AppUpdate(new: same, old: old).prepare() }
        #expect(throws: UpdateFailure.notSnugbar) {
            try AppUpdate(new: URL(filePath: mac.home), old: old).check()
        }
    }

    @Test func theVersionsChangePlacesAndBack() async throws {
        let old = try await app("Applications")
        let new = try await app("New")
        let mark = "57;"
        #expect(setxattr(new.path, "com.apple.quarantine", mark, mark.utf8.count, 0, 0) == 0)
        let (oldMark, newMark) = (FileMark(old.path)?.identity, FileMark(new.path)?.identity)
        let prepared = try AppUpdate(new: new, old: old).prepare()
        // Until now nothing changed.
        #expect(FileMark(old.path)?.identity == oldMark)
        let copy = FileMark(Files.plain(prepared.app))?.identity
        try prepared.swap()
        #expect(FileMark(old.path)?.identity == copy)
        #expect(getxattr(old.path, "com.apple.quarantine", nil, 0, 0, 0) == -1)
        try prepared.swap()
        #expect(FileMark(old.path)?.identity == oldMark)
        prepared.clear()
        #expect(!mac.exists(Files.plain(prepared.folder)) && FileMark(new.path)?.identity == newMark)
    }

    private func run(_ tool: String, _ arguments: [String]) async {
        _ = await CommandTool.run(URL(filePath: tool), arguments, timeout: .seconds(30))
    }

    @Test(arguments: ["zip", "dmg"])
    func aNewVersionComesOutOfItsPackage(_ kind: String) async throws {
        let old = try await app("Applications")
        let new = try await app("New")
        let other = try await app("Other", text: "two")
        let stranger = try await app("Stranger", id: "test.other")
        try mac.write(mac.home + "/Empty/readme.txt")
        let package = UpdatePackage(folder: mac.data.appending(path: "Update/Package"), archives: .test())
        func pack(_ name: String) async throws -> URL {
            let (folder, file) = (mac.home + "/" + name, mac.home + "/\(name).\(kind)")
            // As in the release: a link that must not be followed.
            try? FileManager.default.createSymbolicLink(
                atPath: folder + "/Applications", withDestinationPath: mac.home + "/Applications")
            if kind == "zip" {
                await run("/usr/bin/ditto", ["-c", "-k", "--keepParent", folder, file])
            } else {
                await run("/usr/bin/hdiutil", ["create", "-srcfolder", folder, "-format", "UDZO", file])
            }
            let mark = "0083;0;Safari;"
            #expect(setxattr(file, "com.apple.quarantine", mark, mark.utf8.count, 0, 0) == 0)
            return URL(filePath: file)
        }
        let found = try await package.app(from: try await pack("New"), for: old)
        #expect(package.holds(found) && !package.holds(new) && !package.holds(old))
        #expect(getxattr(found.path, "com.apple.quarantine", nil, 0, 0, 0) == -1)
        let before = FileMark(old.path)?.identity
        let prepared = try AppUpdate(new: found, old: old).prepare()
        try prepared.swap()
        #expect(FileMark(old.path)?.identity != before && AppUpdate.isNewVersion(old, of: new))
        prepared.clear()
        await package.clear()
        #expect(!mac.exists(Files.plain(package.folder)))

        // What isn't ours leaves nothing behind.
        await #expect(throws: UpdateFailure.notOurs) {
            try await package.app(from: try await pack("Other"), for: old)
        }
        await #expect(throws: UpdateFailure.notSnugbar) {
            try await package.app(from: try await pack("Stranger"), for: old)
        }
        await #expect(throws: UpdateFailure.notReadable) {
            try await package.app(from: try await pack("Empty"), for: old)
        }
        let damaged = mac.home + "/Damaged.\(kind)"
        try mac.write(damaged, Data(repeating: 7, count: 9000))
        await #expect(throws: UpdateFailure.notReadable) {
            try await package.app(from: URL(filePath: damaged), for: old)
        }
        #expect(
            !mac.exists(Files.plain(package.folder)) && mac.exists(other.path) && mac.exists(stranger.path))
    }

    @Test func aLockedImageFailsWithoutAsking() async throws {
        let old = try await app("Applications")
        let file = mac.home + "/Locked.dmg"
        let create = Process()
        create.executableURL = URL(filePath: "/usr/bin/hdiutil")
        create.arguments = [
            "create", "-srcfolder", mac.home + "/Applications", "-encryption", "-stdinpass", "-format",
            "UDZO", file,
        ]
        let input = Pipe()
        create.standardInput = input
        create.standardOutput = FileHandle.nullDevice
        create.standardError = FileHandle.nullDevice
        let end = ProcessEnd(of: create)
        try create.run()
        try input.fileHandleForWriting.write(contentsOf: Data("test".utf8))
        try input.fileHandleForWriting.close()
        await end.wait()
        #expect(mac.exists(file))
        let package = UpdatePackage(folder: mac.data.appending(path: "Update/Package"), archives: .test())
        let start = Date.now
        await #expect(throws: UpdateFailure.notReadable) {
            try await package.app(from: URL(filePath: file), for: old)
        }
        #expect(Date.now.timeIntervalSince(start) < 20 && !mac.exists(Files.plain(package.folder)))
    }

    @Test func whatIsHandedOverIsUsedOnce() throws {
        var time = Date.now
        let files = HandoverFiles(folder: mac.data.appending(path: "Update"), now: { time })
        #expect(!files.isAsked && files.take() == nil)
        try files.ask()
        #expect(files.isAsked)
        var next = Handover(awake: .init(end: nil), isMuted: true, hadSettingsOpen: true)
        next.dockTimer = Countdown()
        next.dockTimer?.start(minutes: 5, at: .now)
        files.leave(next)
        let taken = files.take()
        #expect(taken?.isMuted == true && taken?.awake != nil && taken?.dockTimer?.isRunning == true)
        #expect(files.take() == nil && !files.isAsked)
        // Quitting much later is only quitting.
        try files.ask()
        files.leave(next)
        time += 90
        #expect(!files.isAsked && files.take() == nil)
    }

    @Test func theNewVersionGoesOn() {
        let store = ConfigStore(file: mac.data.appending(path: "config.json"))
        store.edit {
            $0.settings.awake.isOn = true
            $0.settings.dock.isOn = true
            $0.settings.notch.isOn = true
        }
        let first = ToolHost.standIns(settings: store)
        first.start()
        let end = Date.now.addingTimeInterval(1000)
        first.awake?.turnOn(until: end)
        first.dock?.startCountdown(minutes: 10)
        first.notch?.startCountdown(minutes: 5)
        first.notch?.toggleCountdown()
        let timer = first.dock?.countdown
        let next = first.handOver()
        #expect(first.tools.isEmpty)
        let second = ToolHost.standIns(settings: store)
        second.start(with: next)
        #expect(second.awake?.isAwake == true && second.awake?.end == end)
        #expect(second.dock?.countdown == timer && second.notch?.countdown.isPaused == true)
        second.stop()
        // Nothing was going on: nothing starts.
        let third = ToolHost.standIns(settings: store)
        third.start(with: Handover())
        #expect(third.awake?.isAwake == false && third.dock?.countdown.isRunning == false)
        third.stop()
    }

    @Test func readsTheAnswerOfGitHub() {
        func read(_ text: String, _ status: Int?) -> ReleaseAnswer {
            GitHubReleases.read(Data(text.utf8), status: status)
        }
        #expect(read(#"{"tag_name": "v0.2.0", "html_url": "https://a.example"}"#, 200) == .latest("v0.2.0"))
        #expect(read("{}", 404) == .nothing)
        for status in [403, 500, nil] { #expect(read(#"{"tag_name": "v1"}"#, status) == .failed) }
        #expect(read("<html>", 200) == .failed && read("{}", 200) == .failed)
        let request = GitHubReleases.request
        #expect(request.url?.scheme == "https" && request.url?.query() == nil && request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "Snugbar")
    }

    /// Answers without the network, and counts.
    private actor FakeGitHub {
        var answer = ReleaseAnswer.nothing
        private(set) var asked = 0
        func set(_ answer: ReleaseAnswer) { self.answer = answer }
        func ask() -> ReleaseAnswer {
            asked += 1
            return answer
        }
    }

    @Test func looksOnlyWhenAsked() async throws {
        let store = ConfigStore(file: mac.data.appending(path: "config.json"))
        let (gitHub, defaults) = (FakeGitHub(), temporaryDefaults())
        var time = Date.now
        func make(_ version: String = "0.1.0") -> NewVersions {
            NewVersions(
                settings: store, defaults: defaults, current: version, now: { time },
                ask: { await gitHub.ask() })
        }
        // Off from the start: no timer. A click still asks, and leaves nothing behind.
        #expect(!store.settings.looksForUpdates)
        let versions = make()
        versions.start()
        #expect(versions.next == nil)
        await versions.check()
        #expect(versions.state == .nothing && versions.next == nil)
        await gitHub.set(.latest("v0.2.0"))
        await versions.check()
        #expect(versions.found?.description == "0.2.0" && versions.next == nil)
        #expect(defaults.object(forKey: "askedForUpdates") == nil)
        versions.stop()

        // On: at once, then a day later, also over a restart.
        store.edit { $0.settings.looksForUpdates = true }
        let second = make()
        second.start()
        #expect(second.next.map { $0.timeIntervalSinceNow < 1 } == true)
        await second.check()
        second.stop()
        #expect(second.next == nil)
        time += 3600
        let third = make()
        third.start()
        #expect(third.found?.description == "0.2.0")
        #expect(third.next.map { $0.timeIntervalSinceNow > 22 * 3600 } == true)
        // Without a connection what was found stays, and it asks again sooner. A strange answer counts the same.
        for answer in [ReleaseAnswer.failed, .latest("nightly; rm")] {
            await gitHub.set(answer)
            await third.check()
            #expect(third.state == .failed && third.found != nil)
            #expect(third.next.map { $0.timeIntervalSinceNow < 3700 } == true)
        }
        third.stop()
        // The new version doesn't offer itself.
        let updated = make("0.2.0")
        updated.start()
        #expect(updated.found == nil)
        store.edit { $0.settings.looksForUpdates = false }
        for _ in 0..<100 where updated.next != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(updated.next == nil && defaults.string(forKey: "foundUpdate") == nil)
        updated.stop()
        // The timer of the second one may have asked too.
        #expect((5...6).contains(await gitHub.asked))
    }

    @Test func aMutedMicrophoneStaysSilent() {
        let store = ConfigStore(file: mac.data.appending(path: "config.json"))
        let (microphones, defaults) = (FakeMicrophones(), temporaryDefaults())
        func make(_ staysMuted: Bool) -> MicMute {
            MicMute(
                settings: store, microphones: microphones, defaults: defaults, staysMuted: staysMuted,
                say: { _ in })
        }
        let before = microphones.all.map(\.isMuted)
        let first = make(false)
        first.toggle()
        let muted = microphones.all.map(\.isMuted)
        #expect(first.isMuted && muted != before)
        var next = Handover()
        first.handOver(to: &next)
        #expect(next.isMuted && microphones.all.map(\.isMuted) == muted)
        let second = make(true)
        #expect(second.isMuted && microphones.all.map(\.isMuted) == muted)
        second.stop()
        #expect(microphones.all.map(\.isMuted) == before)
        // The new version never came: the next ordinary start gives them back.
        let third = make(false)
        third.toggle()
        third.handOver(to: &next)
        let last = make(false)
        #expect(!last.isMuted && microphones.all.map(\.isMuted) == before)
        last.stop()
    }
}
