import AppKit
import SnugbarCore

/// One key as macOS reports it. Lives only until it is turned into text.
struct KeyFacts: Sendable {
    let keyCode: UInt16
    let modifiers: Shortcut.Modifiers
    let characters: String
}

@MainActor
protocol KeyTapping: AnyObject {
    /// - Returns: false when macOS refused.
    func start(
        seesClicks: Bool, onKey: @escaping @MainActor (KeyFacts) -> Void,
        onClick: @escaping @MainActor () -> Void
    ) -> Bool
    func stop()
}

/// Listens only, so it can never hold up or change typing. macOS hides password fields from it.
final class KeyTap: KeyTapping {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var onKey: (@MainActor (KeyFacts) -> Void)?
    private var onClick: (@MainActor () -> Void)?

    func start(
        seesClicks: Bool, onKey: @escaping @MainActor (KeyFacts) -> Void,
        onClick: @escaping @MainActor () -> Void
    ) -> Bool {
        stop()
        let types: [CGEventType] = [.keyDown] + (seesClicks ? [.leftMouseDown, .rightMouseDown] : [])
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                eventsOfInterest: types.reduce(0) { $0 | (1 << $1.rawValue) }, callback: noticeKeyEvent,
                userInfo: Unmanaged.passUnretained(self).toOpaque()),
            let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        else { return false }
        self.tap = tap
        self.source = source
        self.onKey = onKey
        self.onClick = onClick
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    /// Must be called before letting go of this object, after `start`.
    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        source = nil
        onKey = nil
        onClick = nil
    }

    fileprivate func notice(_ type: CGEventType, _ key: KeyFacts?) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .keyDown: if let key { onKey?(key) }
        case .leftMouseDown, .rightMouseDown: onClick?()
        default: break
        }
    }
}

extension KeyFacts {
    /// Nil for a key that is only held, and for keys that a program presses: a password manager types secrets that way.
    init?(_ event: CGEvent) {
        guard event.getIntegerValueField(.eventSourceUnixProcessID) == 0,
            event.getIntegerValueField(.keyboardEventAutorepeat) == 0
        else { return nil }
        keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags
        var modifiers: Shortcut.Modifiers = []
        if flags.contains(.maskCommand) { modifiers.insert(.command) }
        if flags.contains(.maskShift) { modifiers.insert(.shift) }
        if flags.contains(.maskAlternate) { modifiers.insert(.option) }
        if flags.contains(.maskControl) { modifiers.insert(.control) }
        self.modifiers = modifiers
        var length = 0
        var units = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(
            maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
        characters = String(utf16CodeUnits: units, count: min(length, units.count))
    }
}

/// Runs on the main run loop, where the tap's source was added.
private func noticeKeyEvent(
    _ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent, _ context: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let context {
        let address = UInt(bitPattern: context)
        let key = type == .keyDown ? KeyFacts(event) : nil
        MainActor.assumeIsolated {
            guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
            Unmanaged<KeyTap>.fromOpaque(pointer).takeUnretainedValue().notice(type, key)
        }
    }
    return Unmanaged.passUnretained(event)
}
