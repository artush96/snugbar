import Foundation
import SnugbarCore

/// What the running Snugbar leaves for the new version, so an update interrupts nothing.
struct Handover: Codable, Equatable {
    struct Awake: Codable, Equatable {
        var end: Date?
        var app: LinkedApp?
        var file: URL?
    }

    var awake: Awake?
    /// Nil from versions without rules.
    var isAwakePaused: Bool?
    /// The microphones stay muted, so nobody is heard during the update.
    var isMuted = false
    var dockTimer: Countdown?
    var notchTimer: Countdown?
    var hadSettingsOpen = false
}

/// The place where the two versions meet. Both files go as soon as they were used.
struct HandoverFiles {
    /// Older ones are from an update that didn't happen.
    private static let freshFor: TimeInterval = 60

    var folder = ConfigStore.defaultFile.deletingLastPathComponent().appending(path: "Update")
    var now: () -> Date = { .now }
    private var asked: URL { folder.appending(path: "asked") }
    private var state: URL { folder.appending(path: "state.json") }

    private func isFresh(_ file: URL) -> Bool {
        let values = try? FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))
        guard let date = values?[.modificationDate] as? Date else { return false }
        return abs(now().timeIntervalSince(date)) < Self.freshFor
    }

    /// Called by the new version, before it asks the old one to quit.
    func ask() throws { try Files.writePrivately(Data(), to: asked) }
    /// Whether the old version quits for an update and not because the user wants it gone.
    var isAsked: Bool { isFresh(asked) }

    func leave(_ handover: Handover) {
        guard let data = try? JSONEncoder().encode(handover) else { return }
        try? Files.writePrivately(data, to: state)
    }

    /// Works once.
    func take() -> Handover? {
        defer { clear() }
        guard isFresh(state), let data = try? Data(contentsOf: state) else { return nil }
        return try? JSONDecoder().decode(Handover.self, from: data)
    }

    func clear() { for file in [asked, state] { try? FileManager.default.removeItem(at: file) } }
}
