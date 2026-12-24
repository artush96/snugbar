import CoreAudio
import Foundation

struct Microphone: Equatable {
    /// macOS' lasting name for the device, not its number of today.
    let id: String
    let isDefault: Bool
    /// Nil when macOS offers no way to silence it.
    let isMuted: Bool?
    /// Nil for one with a real mute, whose volume we never touch.
    let volume: Float?
}

@MainActor
protocol MicrophoneControlling: AnyObject {
    var all: [Microphone] { get }
    /// - Parameter volume: for a microphone without a mute, the volume to go back to.
    func set(_ id: String, isMuted: Bool, volume: Float?)
    func listen(_ onChange: @escaping @MainActor () -> Void)
    func stop()
}

/// Every microphone macOS knows. Changes only its mute or volume and never records, so it needs no permission.
final class Microphones: MicrophoneControlling {
    /// For a microphone that was at zero before we ever saw it.
    private static let usualVolume: Float = 0.5
    private static let mute = AudioObjects.address(
        kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput)
    private static let list = AudioObjects.address(kAudioHardwarePropertyDevices)
    private static let usual = AudioObjects.address(kAudioHardwarePropertyDefaultInputDevice)

    private var listener: AudioListener?

    var all: [Microphone] {
        let usual = AudioObjects.number(AudioObjects.system, Self.usual, as: AudioObjectID.self)
        return devices.compactMap { device in
            guard let id = AudioObjects.text(device, kAudioDevicePropertyDeviceUID) else { return nil }
            if canMute(device), let isMuted = AudioObjects.number(device, Self.mute, as: UInt32.self) {
                return Microphone(id: id, isDefault: device == usual, isMuted: isMuted != 0, volume: nil)
            }
            let volume = volumes(device).compactMap { AudioObjects.number(device, $0, as: Float.self) }.max()
            return Microphone(
                id: id, isDefault: device == usual, isMuted: volume.map { $0 == 0 }, volume: volume)
        }
    }

    func set(_ id: String, isMuted: Bool, volume: Float?) {
        guard
            let device = devices.first(where: { AudioObjects.text($0, kAudioDevicePropertyDeviceUID) == id })
        else { return }
        if canMute(device) {
            _ = AudioObjects.set(device, Self.mute, to: UInt32(isMuted ? 1 : 0))
        } else {
            let next = isMuted ? 0 : volume ?? Self.usualVolume
            for address in volumes(device) { _ = AudioObjects.set(device, address, to: next) }
        }
    }

    func listen(_ onChange: @escaping @MainActor () -> Void) {
        stop()
        listener = AudioListener { [weak self] in
            // A microphone may have come or gone.
            self?.follow()
            onChange()
        }
        follow()
    }

    func stop() {
        listener?.stop()
        listener = nil
        followed = []
    }

    private var followed: [AudioObjectID] = []

    private func follow() {
        let devices = devices
        guard devices != followed else { return }
        followed = devices
        listener?.follow(
            [(AudioObjects.system, Self.list), (AudioObjects.system, Self.usual)]
                + devices.flatMap { device in
                    ([Self.mute] + volumes(device)).map { (device, $0) }
                })
    }

    private var devices: [AudioObjectID] {
        AudioObjects.objects(AudioObjects.system, Self.list).filter {
            AudioObjects.size(
                $0, AudioObjects.address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput)) > 0
        }
    }

    private func canMute(_ device: AudioObjectID) -> Bool {
        var address = Self.mute
        var canSet = DarwinBoolean(false)
        return AudioObjectHasProperty(device, &address)
            && AudioObjectIsPropertySettable(device, &address, &canSet) == noErr && canSet.boolValue
    }

    /// One for the whole device, or one for each side.
    private func volumes(_ device: AudioObjectID) -> [AudioObjectPropertyAddress] {
        let found = (0...2).map {
            AudioObjects.address(
                kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeInput, element: UInt32($0))
        }.filter {
            var address = $0
            return AudioObjectHasProperty(device, &address)
        }
        return found.first?.mElement == kAudioObjectPropertyElementMain ? Array(found.prefix(1)) : found
    }
}
