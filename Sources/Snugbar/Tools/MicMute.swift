import Foundation
import Observation
import SnugbarCore

/// Silences every microphone with one key, and gives them back as they were.
@MainActor
@Observable
final class MicMute: Tool {
    private(set) var isMuted = false
    /// macOS offers no way to silence the microphone in use.
    private(set) var hasFailed = false
    private(set) var isShortcutTaken = false
    private(set) var isHoldTaken = false

    /// Kept while something is muted, so the next start can give it back after a crash.
    private static let silencedKey = "silencedMicrophones"
    /// For one with a real mute.
    private static let noVolume = -1.0

    @ObservationIgnored private let settings: ConfigStore
    @ObservationIgnored private let microphones: any MicrophoneControlling
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let message = MessagePanel()
    @ObservationIgnored private let say: ((String) -> Void)?
    @ObservationIgnored private let hotKey = HotKey()
    @ObservationIgnored private let holdKey = HotKey()
    @ObservationIgnored private var state = MicState()
    @ObservationIgnored private var known: Set<String> = []

    /// What we muted, with the volume from before.
    @ObservationIgnored private var silenced: [String: Double] {
        didSet {
            if silenced.isEmpty {
                defaults.removeObject(forKey: Self.silencedKey)
            } else {
                defaults.set(silenced, forKey: Self.silencedKey)
            }
        }
    }

    @ObservationIgnored var isSuspended = false {
        didSet { if isSuspended != oldValue { followShortcuts() } }
    }

    /// - Parameters:
    ///   - staysMuted: after an update, where the version before left them silent on purpose.
    ///   - say: shows the message. Tests replace it.
    init(
        settings: ConfigStore, microphones: any MicrophoneControlling = Microphones(),
        defaults: UserDefaults = .standard, staysMuted: Bool = false, say: ((String) -> Void)? = nil
    ) {
        self.settings = settings
        self.microphones = microphones
        self.defaults = defaults
        self.say = say
        silenced = defaults.dictionary(forKey: Self.silencedKey) as? [String: Double] ?? [:]
        if !staysMuted { giveBack() }
        let found = microphones.all
        known = Set(found.map(\.id))
        let states = found.compactMap(\.isMuted)
        state.adopt(!states.isEmpty && states.allSatisfy(\.self))
        isMuted = state.isMuted
        microphones.listen { [weak self] in self?.notice() }
        hotKey.onPress = { [weak self] in self?.change { $0.toggle() } }
        holdKey.onPress = { [weak self] in self?.change { $0.hold() } }
        holdKey.onRelease = { [weak self] in self?.change { $0.release() } }
    }

    private var options: MicSettings { settings.settings.mic }

    func run(_ action: ToolAction) throws(ActionFailure) {
        toggle()
        if hasFailed { throw .micRefused }
    }

    func toggle() { change { $0.toggle() } }

    func settingsChanged() { followShortcuts() }

    /// Nobody may be heard while the new version starts. If it never does, the next start gives them back.
    func handOver(to next: inout Handover) {
        microphones.stop()
        next.isMuted = isMuted && !silenced.isEmpty
        if !next.isMuted { giveBack() }
        end()
    }

    func stop() {
        microphones.stop()
        giveBack()
        end()
    }

    private func end() {
        hotKey.stop()
        holdKey.stop()
        message.close()
    }

    private func change(_ edit: (inout MicState) -> Void) {
        let before = state.isMuted
        edit(&state)
        guard state.isMuted != before else { return }
        apply()
        tell()
    }

    private func apply() {
        let isMuted = state.isMuted
        for microphone in microphones.all {
            guard let current = microphone.isMuted else { continue }
            if isMuted, !current {
                silenced[microphone.id] = microphone.volume.map(Double.init) ?? Self.noVolume
                microphones.set(microphone.id, isMuted: true, volume: nil)
            } else if !isMuted {
                if current {
                    microphones.set(microphone.id, isMuted: false, volume: volume(of: microphone.id))
                }
                silenced[microphone.id] = nil
            }
        }
        // Believe what macOS says now, not what we asked for.
        let inUse = microphones.all.first(where: \.isDefault)
        hasFailed = isMuted && inUse.map { $0.isMuted != true } == true
        if hasFailed { state.adopt(false) }
        self.isMuted = state.isMuted
    }

    /// Something changed at a microphone. Our own changes also arrive here, and agree with the state.
    private func notice() {
        let found = microphones.all
        let old = found.filter { known.contains($0.id) }
        known = Set(found.map(\.id))
        let isMuted = state.isMuted
        if old.contains(where: { $0.isMuted == !isMuted }) {
            state.adopt(!isMuted)
            apply()
            tell()
        } else if isMuted, found.contains(where: { $0.isMuted == false }) {
            // New ones join the silence.
            apply()
        }
    }

    /// Only what we took. A microphone the user had muted stays muted.
    private func giveBack() {
        let present = Set(microphones.all.map(\.id))
        for id in silenced.keys where present.contains(id) {
            microphones.set(id, isMuted: false, volume: volume(of: id))
            silenced[id] = nil
        }
    }

    private func volume(of id: String) -> Float? {
        silenced[id].flatMap { $0 == Self.noVolume ? nil : Float($0) }
    }

    private func tell() {
        guard options.showsMessage || hasFailed else { return }
        let text = hasFailed ? Strings.micFailed : isMuted ? Strings.micMuted : Strings.micLive
        if let say { return say(text) }
        message.show(text, symbol: isMuted ? "mic.slash.fill" : "mic.fill", seconds: 1.2)
    }

    private func followShortcuts() {
        isShortcutTaken = !hotKey.set(isSuspended ? nil : options.shortcut)
        isHoldTaken = !holdKey.set(isSuspended ? nil : options.holdShortcut)
        // Its release would never arrive.
        if isSuspended { change { $0.release() } }
    }
}
