import CoreAudio
import Foundation

/// Calls from system threads, brought to the main one. Holds a number and not an object, so a call that arrives after the
/// listener is gone finds nothing.
@MainActor
enum Relays {
    private static var actions: [UInt: @MainActor () -> Void] = [:]
    private static var lastID: UInt = 0

    static var count: Int { actions.count }

    static func add(_ action: @escaping @MainActor () -> Void) -> UInt {
        lastID += 1
        actions[lastID] = action
        return lastID
    }

    static func remove(_ id: UInt) { actions[id] = nil }

    nonisolated static func call(_ context: UnsafeMutableRawPointer?) {
        let id = UInt(bitPattern: context)
        DispatchQueue.main.async { MainActor.assumeIsolated { actions[id]?() } }
    }
}

/// Reads and writes facts of macOS' audio objects: devices, and programs that use them.
enum AudioObjects {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(
        _ selector: AudioObjectPropertySelector,
        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    static func size(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> UInt32 {
        var address = address
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr ? size : 0
    }

    static func objects(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> [AudioObjectID] {
        var address = address
        var size = size(object, address)
        let width = MemoryLayout<AudioObjectID>.size
        var found = [AudioObjectID](repeating: 0, count: Int(size) / width)
        guard !found.isEmpty, AudioObjectGetPropertyData(object, &address, 0, nil, &size, &found) == noErr
        else { return [] }
        return Array(found.prefix(Int(size) / width))
    }

    static func number<Value: Numeric & BitwiseCopyable>(
        _ object: AudioObjectID, _ address: AudioObjectPropertyAddress, as: Value.Type = Value.self
    ) -> Value? {
        var address = address
        guard AudioObjectHasProperty(object, &address) else { return nil }
        var size = UInt32(MemoryLayout<Value>.size)
        var value: Value = 0
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    static func text(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        let text = value?.takeRetainedValue() as String?
        return text?.isEmpty == false ? text : nil
    }

    static func set<Value: BitwiseCopyable>(
        _ object: AudioObjectID, _ address: AudioObjectPropertyAddress, to value: Value
    ) -> Bool {
        var address = address
        var value = value
        var canSet = DarwinBoolean(false)
        guard AudioObjectHasProperty(object, &address),
            AudioObjectIsPropertySettable(object, &address, &canSet) == noErr, canSet.boolValue
        else { return false }
        return AudioObjectSetPropertyData(
            object, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value) == noErr
    }
}

/// Tells when facts of audio objects change.
@MainActor
final class AudioListener {
    typealias Fact = (object: AudioObjectID, address: AudioObjectPropertyAddress)

    private let id: UInt
    private var facts: [Fact] = []

    init(_ action: @escaping @MainActor () -> Void) { id = Relays.add(action) }

    /// Replaces what was followed before.
    func follow(_ next: [Fact]) {
        for fact in facts {
            var address = fact.address
            AudioObjectRemovePropertyListener(fact.object, &address, audioChanged, context)
        }
        facts = next.filter { fact in
            var address = fact.address
            return AudioObjectAddPropertyListener(fact.object, &address, audioChanged, context) == noErr
        }
    }

    /// Must be called before letting go of this object.
    func stop() {
        follow([])
        Relays.remove(id)
    }

    private var context: UnsafeMutableRawPointer? { UnsafeMutableRawPointer(bitPattern: id) }
}

private func audioChanged(
    _: AudioObjectID, _: UInt32, _: UnsafePointer<AudioObjectPropertyAddress>,
    _ context: UnsafeMutableRawPointer?
) -> OSStatus {
    Relays.call(context)
    return noErr
}
