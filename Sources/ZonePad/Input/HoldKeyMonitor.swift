import AppKit
import ZonePadCore

/// Reports when the activation key alone is held, and when any other key interrupts it.
///
/// It learns only that *a* key was pressed. Which key is never read or stored.
@MainActor
final class HoldKeyMonitor {
    enum Signal: Equatable {
        case pressed, released, interrupted
        /// Some key was pressed while the activation key was up.
        case typed
    }

    /// Marks events ZonePad sends itself, so its own shortcuts don't count as another key.
    static let ownEventMark: Int64 = 0x5A50_4144

    var key = HoldKey.rightCommand {
        didSet { if key != oldValue { endHold() } }
    }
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
            onSignal?(isHeld ? .interrupted : .typed)
            return
        }
        let keys = ModifierKeys(flags: event.modifierFlags.rawValue, holdKey: key)
        switch (isHeld, keys.isHeld, keys.others) {
        case (false, true, false): beginHold()
        case (true, false, _): endHold()
        case (true, true, true): onSignal?(.interrupted)
        default: break
        }
    }

    private func beginHold() {
        isHeld = true
        let flag = key.eventFlag
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                let flags = CGEventSource.flagsState(.combinedSessionState)
                if !flags.contains(flag) { self?.endHold() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
        onSignal?(.pressed)
    }
}

/// Left and right modifiers, from the device bits in IOLLEvent.h.
struct ModifierKeys: Equatable {
    let isHeld: Bool
    let others: Bool

    /// Left and right Control, Shift, Option and Command, then fn.
    private static let all: UInt = 0x01 | 0x2000 | 0x02 | 0x04 | 0x20 | 0x40 | 0x08 | 0x10 | 0x80_0000

    init(flags: UInt, holdKey: HoldKey) { self.init(flags: flags, bits: holdKey.deviceBit) }

    init(flags: UInt, bits: UInt) {
        isHeld = flags & bits != 0
        others = flags & Self.all & ~bits != 0
    }
}

extension HoldKey {
    var deviceBit: UInt {
        switch self {
        case .rightCommand: 0x10
        case .rightOption: 0x40
        case .leftControl: 0x01
        case .function: 0x80_0000
        }
    }

    var eventFlag: CGEventFlags {
        switch self {
        case .rightCommand: .maskCommand
        case .rightOption: .maskAlternate
        case .leftControl: .maskControl
        case .function: .maskSecondaryFn
        }
    }
}
