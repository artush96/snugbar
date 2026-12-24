import AppKit
import ZonePadCore

@MainActor
protocol ActionRunning {
    func run(_ action: ZoneAction) async throws(ActionFailure)
}

enum ActionFailure: Error, Equatable {
    case appNotFound
    case appDidNotOpen
    case eventNotCreated
}

struct ActionRunner: ActionRunning {
    func run(_ action: ZoneAction) async throws(ActionFailure) {
        switch action {
        case .openApp(let bundleID): try await openApp(bundleID)
        case .shortcut(let shortcut): try press(shortcut)
        case .media(let key): try press(key)
        }
    }

    private func openApp(_ bundleID: String) async throws(ActionFailure) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            throw .appNotFound
        }
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
        } catch {
            Log.actions.error("Could not open an app: \(error.localizedDescription, privacy: .public)")
            throw .appDidNotOpen
        }
    }

    private func press(_ shortcut: Shortcut) throws(ActionFailure) {
        // A private source, so the Command key being held is not mixed into the shortcut.
        let source = CGEventSource(stateID: .privateState)
        for isDown in [true, false] {
            guard
                let event = CGEvent(
                    keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: isDown)
            else { throw .eventNotCreated }
            event.flags = CGEventFlags(shortcut.modifiers)
            event.setIntegerValueField(.eventSourceUserData, value: HoldKeyMonitor.ownEventMark)
            event.post(tap: .cghidEventTap)
        }
    }

    private func press(_ key: MediaKey) throws(ActionFailure) {
        for isDown in [true, false] {
            guard
                let event = NSEvent.otherEvent(
                    with: .systemDefined, location: .zero,
                    modifierFlags: .init(rawValue: isDown ? 0xA00 : 0xB00),
                    timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                    data1: key.eventData(isDown: isDown), data2: -1)?.cgEvent
            else { throw .eventNotCreated }
            event.post(tap: .cghidEventTap)
        }
    }
}

extension MediaKey {
    /// NX_KEYTYPE_* values from ev_keymap.h.
    var systemCode: Int {
        switch self {
        case .volumeUp: 0
        case .volumeDown: 1
        case .mute: 7
        case .playPause: 16
        case .next: 17
        case .previous: 18
        }
    }

    func eventData(isDown: Bool) -> Int {
        (systemCode << 16) | ((isDown ? 0xA : 0xB) << 8)
    }
}

extension CGEventFlags {
    init(_ modifiers: Shortcut.Modifiers) {
        self = []
        if modifiers.contains(.command) { insert(.maskCommand) }
        if modifiers.contains(.shift) { insert(.maskShift) }
        if modifiers.contains(.option) { insert(.maskAlternate) }
        if modifiers.contains(.control) { insert(.maskControl) }
    }
}
