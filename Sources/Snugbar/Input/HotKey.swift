import Carbon.HIToolbox
import SnugbarCore

/// One shortcut that works in every app. macOS reports only this shortcut, so no permission is needed.
@MainActor
final class HotKey {
    private static let signature: OSType = 0x534E_5547
    private static var lastID: UInt32 = 0

    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?

    let id: EventHotKeyID
    private var current: Shortcut?
    private var registered: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init() {
        Self.lastID += 1
        id = EventHotKeyID(signature: Self.signature, id: Self.lastID)
    }

    /// - Returns: false when the shortcut can't be used, for example because another app has it.
    @discardableResult
    func set(_ shortcut: Shortcut?) -> Bool {
        if shortcut == current, shortcut == nil || registered != nil { return true }
        if let registered { UnregisterEventHotKey(registered) }
        registered = nil
        current = shortcut
        guard let shortcut else { return true }
        guard shortcut.isSafeEverywhere, listen() else { return false }
        return RegisterEventHotKey(
            UInt32(shortcut.keyCode), shortcut.modifiers.carbon, id, GetApplicationEventTarget(), 0,
            &registered) == noErr
    }

    private func listen() -> Bool {
        guard handler == nil else { return true }
        let kinds = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        // The handler points at this object, so `stop` must come before letting go of it.
        return InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, info in
                var pressed = EventHotKeyID()
                guard let info,
                    GetEventParameter(
                        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                        nil,
                        MemoryLayout<EventHotKeyID>.size, nil, &pressed) == noErr
                else { return OSStatus(eventNotHandledErr) }
                let id = pressed.id
                let isPress = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                return MainActor.assumeIsolated {
                    let hotKey = Unmanaged<HotKey>.fromOpaque(info).takeUnretainedValue()
                    // Every shortcut has its own handler, and macOS asks them all until one takes it.
                    guard hotKey.id.id == id else { return OSStatus(eventNotHandledErr) }
                    (isPress ? hotKey.onPress : hotKey.onRelease)?()
                    return noErr
                }
            }, kinds.count, kinds, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr
    }

    /// Call before letting go of this object.
    func stop() {
        set(nil)
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}

extension Shortcut.Modifiers {
    fileprivate var carbon: UInt32 {
        var keys = 0
        if contains(.command) { keys |= cmdKey }
        if contains(.shift) { keys |= shiftKey }
        if contains(.option) { keys |= optionKey }
        if contains(.control) { keys |= controlKey }
        return UInt32(keys)
    }
}
