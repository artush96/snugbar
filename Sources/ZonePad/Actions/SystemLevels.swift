import AudioToolbox
import CoreAudio
import CoreGraphics
import Foundation
import ZonePadCore

/// Reads how loud and how bright the Mac is now, from 0 to 1. Nil when this Mac doesn't say.
@MainActor
enum SystemLevels {
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32

    /// Private framework, so it may be missing. The sliders work without it and just show no level.
    private static let getBrightness: GetBrightness? = {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let handle = dlopen(path, RTLD_NOW), let symbol = dlsym(handle, "DisplayServicesGetBrightness")
        else { return nil }
        return unsafeBitCast(symbol, to: GetBrightness.self)
    }()

    static func read(_ slider: EdgeSlider) -> Double? {
        switch slider {
        case .off: nil
        case .volume: volume()
        case .brightness: brightness()
        }
    }

    private static func brightness() -> Double? {
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        var value: Float = 0
        guard let getBrightness, CGGetOnlineDisplayList(16, &displays, &count) == .success,
            let builtIn = displays.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 }),
            getBrightness(builtIn, &value) == 0
        else { return nil }
        return clamp(value)
    }

    private static func volume() -> Double? {
        var output = AudioDeviceID(0)
        guard
            read(
                AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice,
                kAudioObjectPropertyScopeGlobal, into: &output)
        else { return nil }
        var isMuted: UInt32 = 0
        if read(output, kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput, into: &isMuted),
            isMuted != 0
        {
            return 0
        }
        var value: Float = 0
        guard
            read(
                output, kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                kAudioDevicePropertyScopeOutput,
                into: &value)
        else { return nil }
        return clamp(value)
    }

    private static func read<Value: BitwiseCopyable>(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope,
        into value: inout Value
    ) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr
    }

    private static func clamp(_ value: Float) -> Double? {
        value.isFinite ? Double(min(max(value, 0), 1)) : nil
    }
}
