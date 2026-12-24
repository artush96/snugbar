import AudioToolbox
import CoreAudio
import CoreGraphics
import Foundation
import ZonePadCore

/// Reads how loud and how bright the Mac and its keyboard are now, from 0 to 1. Nil when this Mac doesn't say.
/// The sliders press keys to change them. Only cancelling a slide sets a level directly.
@MainActor
enum SystemLevels {
    static func read(_ slider: EdgeSlider) -> Double? {
        switch slider {
        // `NowPlaying` reads media, because that takes a moment.
        case .off, .media: nil
        case .volume: volume()
        case .brightness: screen.flatMap { clamp($0.level) }
        case .keyboard: keyboard.flatMap { clamp($0.level) }
        }
    }

    /// Remembers the level as it is now. Run the result to put it back. Nil when this Mac can't do that.
    static func restorer(_ slider: EdgeSlider) -> (@MainActor () -> Void)? {
        switch slider {
        case .off, .media:
            return nil
        case .volume:
            guard let output, let level: Float = read(output, volumeProperty),
                isSettable(output, volumeProperty)
            else { return nil }
            let isMuted: UInt32? = read(output, muteProperty)
            return {
                write(level, to: output, volumeProperty)
                if let isMuted { write(isMuted, to: output, muteProperty) }
            }
        case .brightness:
            guard let setScreen, let screen else { return nil }
            return { _ = setScreen(screen.display, screen.level) }
        case .keyboard:
            let set = NSSelectorFromString("setBrightness:forKeyboard:")
            guard let keyboard, let keyboardClient, keyboardClient.responds(to: set) else { return nil }
            return {
                let write = unsafeBitCast(keyboardClient.method(for: set), to: SetKeyboard.self)
                _ = write(keyboardClient, set, keyboard.level, keyboard.id)
            }
        }
    }

    private static func clamp(_ value: Float) -> Double? {
        value.isFinite ? Double(min(max(value, 0), 1)) : nil
    }

    // MARK: Screen. A private framework, so it may be missing.

    private typealias GetScreen = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetScreen = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let displayServices = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getScreen = displayServices.flatMap { dlsym($0, "DisplayServicesGetBrightness") }
        .map { unsafeBitCast($0, to: GetScreen.self) }
    private static let setScreen = displayServices.flatMap { dlsym($0, "DisplayServicesSetBrightness") }
        .map { unsafeBitCast($0, to: SetScreen.self) }

    private static var screen: (display: CGDirectDisplayID, level: Float)? {
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        var level: Float = 0
        guard let getScreen, CGGetOnlineDisplayList(16, &displays, &count) == .success,
            let builtIn = displays.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 }),
            getScreen(builtIn, &level) == 0
        else { return nil }
        return (builtIn, level)
    }

    // MARK: Keyboard. Private like the screen's, and missing on a Mac without a lit keyboard.

    private typealias GetKeyboard = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias SetKeyboard = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool

    private static let keyboardClient: NSObject? = {
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW)
        return (NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type)?.init()
    }()

    private static var keyboard: (id: UInt64, level: Float)? {
        let list = NSSelectorFromString("copyKeyboardBacklightIDs")
        let get = NSSelectorFromString("brightnessForKeyboard:")
        guard let keyboardClient, keyboardClient.responds(to: list), keyboardClient.responds(to: get),
            let ids = keyboardClient.perform(list)?.takeRetainedValue() as? [NSNumber], let id = ids.first
        else { return nil }
        let read = unsafeBitCast(keyboardClient.method(for: get), to: GetKeyboard.self)
        return (id.uint64Value, read(keyboardClient, get, id.uint64Value))
    }

    // MARK: Volume

    private static let volumeProperty = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static let muteProperty = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    private static var output: AudioDeviceID? {
        read(
            AudioObjectID(kAudioObjectSystemObject),
            AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain))
    }

    private static func volume() -> Double? {
        guard let output else { return nil }
        let isMuted: UInt32? = read(output, muteProperty)
        if let isMuted, isMuted != 0 { return 0 }
        let level: Float? = read(output, volumeProperty)
        return level.flatMap(clamp)
    }

    private static func read<Value: BitwiseCopyable & ExpressibleByIntegerLiteral>(
        _ object: AudioObjectID, _ property: AudioObjectPropertyAddress
    ) -> Value? {
        var property = property
        var value: Value = 0
        var size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(object, &property, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func write<Value: BitwiseCopyable>(
        _ value: Value, to object: AudioObjectID, _ property: AudioObjectPropertyAddress
    ) {
        var property = property
        var value = value
        AudioObjectSetPropertyData(
            object, &property, 0, nil, UInt32(MemoryLayout<Value>.size), &value)
    }

    private static func isSettable(_ object: AudioObjectID, _ property: AudioObjectPropertyAddress) -> Bool {
        var property = property
        var answer = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(object, &property, &answer) == noErr && answer.boolValue
    }
}
