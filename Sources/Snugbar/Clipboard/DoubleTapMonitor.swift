import AppKit
import SnugbarCore

/// Reports two quick taps on a modifier key. Other keys and clicks only cancel: which ones is never read.
@MainActor
final class DoubleTapMonitor {
    var key = HistoryKey.off {
        didSet { if key != oldValue { taps = DoubleTap() } }
    }
    var onDoubleTap: (() -> Void)?

    private var taps = DoubleTap()
    private var monitors: [Any] = []

    func start() {
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [
            .flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown,
        ]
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
        taps = DoubleTap()
    }

    private func handle(_ event: NSEvent) {
        guard key != .off else { return }
        if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == HoldKeyMonitor.ownEventMark { return }
        guard event.type == .flagsChanged else {
            taps.interrupt()
            return
        }
        let keys = ModifierKeys(flags: event.modifierFlags.rawValue, bits: key.deviceBits)
        if taps.modifiersChanged(isDown: keys.isHeld, others: keys.others, at: event.timestamp) {
            onDoubleTap?()
        }
    }
}

extension HistoryKey {
    /// The left and right key, from IOLLEvent.h.
    var deviceBits: UInt {
        switch self {
        case .command: 0x08 | 0x10
        case .option: 0x20 | 0x40
        case .control: 0x01 | 0x2000
        case .off: 0
        }
    }
}
