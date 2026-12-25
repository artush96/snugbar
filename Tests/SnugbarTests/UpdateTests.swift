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
