import AppKit

/// Reports when Right Command alone is held, and when any other key interrupts it.
///
/// It learns only that *a* key was pressed. Which key is never read or stored.
@MainActor
final class HoldKeyMonitor {
    enum Signal: Equatable {
        case pressed, released, interrupted
    }

    /// Marks events ZonePad sends itself, so its own shortcuts don't count as another key.
    static let ownEventMark: Int64 = 0x5A50_4144

    var onSignal: ((Signal) -> Void)?

    private var monitors: [Any] = []
    private var watchdog: Timer?
    private(set) var isHeld = false

    func start() {
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown]
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: mask, handler: { [weak self] in self?.handle($0) })
        {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: mask,
            handler: { [weak self] event in
                self?.handle(event)
                return event
            })
        {
            monitors.append(local)
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        endHold()
    }

    /// Ends a hold whose key-up was never delivered, such as when the screen locked.
    func endHold() {
        watchdog?.invalidate()
        watchdog = nil
        guard isHeld else { return }
        isHeld = false
        onSignal?(.released)
    }

    private func handle(_ event: NSEvent) {
        if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == Self.ownEventMark { return }
        guard event.type == .flagsChanged else {
            if isHeld { onSignal?(.interrupted) }
            return
        }
        let keys = ModifierKeys(flags: event.modifierFlags.rawValue)
        switch (isHeld, keys.rightCommand, keys.others) {
        case (false, true, false): beginHold()
        case (true, false, _): endHold()
        case (true, true, true): onSignal?(.interrupted)
        default: break
        }
    }

    private func beginHold() {
        isHeld = true
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                let flags = CGEventSource.flagsState(.combinedSessionState)
                if !flags.contains(.maskCommand) { self?.endHold() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
        onSignal?(.pressed)
    }
}

/// Left and right modifiers, from the device bits in IOLLEvent.h.
struct ModifierKeys: Equatable {
    let rightCommand: Bool
    let others: Bool

    init(flags: UInt) {
        rightCommand = flags & 0x10 != 0
        // Left and right Control, Shift, Option, plus left Command.
        others = flags & (0x01 | 0x2000 | 0x02 | 0x04 | 0x20 | 0x40 | 0x08) != 0
    }
}
