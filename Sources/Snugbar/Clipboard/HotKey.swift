import Carbon.HIToolbox
import SnugbarCore

/// One shortcut that works in every app. macOS reports only this shortcut, so no permission is needed.
@MainActor
final class HotKey {
    var onPress: (() -> Void)?

    private var current: Shortcut?
    private var registered: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// - Returns: false when the shortcut can't be used, for example because another app has it.
    @discardableResult
    func set(_ shortcut: Shortcut?) -> Bool {
        if shortcut == current, shortcut == nil || registered != nil { return true }
        if let registered { UnregisterEventHotKey(registered) }
        registered = nil
        current = shortcut
        guard let shortcut else { return true }
        guard shortcut.isSafeEverywhere, listen() else { return false }
        let id = EventHotKeyID(signature: 0x534E_5547, id: 1)
        return RegisterEventHotKey(
            UInt32(shortcut.keyCode), shortcut.modifiers.carbon, id, GetApplicationEventTarget(), 0,
            &registered) == noErr
    }

    private func listen() -> Bool {
        guard handler == nil else { return true }
        var pressed = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // This object lives as long as the app does.
        return InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, info in
                guard let info else { return OSStatus(eventNotHandledErr) }
                MainActor.assumeIsolated {
                    Unmanaged<HotKey>.fromOpaque(info).takeUnretainedValue().onPress?()
                }
                return noErr
            }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr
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
