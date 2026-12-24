import AppKit
import ZonePadCore

/// Keeps the pointer still and swallows clicks while a finger is choosing a zone.
///
/// The event tap is off except during a hold. If ZonePad stalls, macOS disables the tap by itself and
/// the pointer works again.
@MainActor
final class PointerGuard {
    enum Failure: Error { case tapRefused }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var filter = ClickFilter()
    private var isActive = false
    private var isTracking = false

    func install() throws(Failure) {
        guard tap == nil else { return }
        let types: [CGEventType] = [
            .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .rightMouseDragged,
            .otherMouseDown, .otherMouseUp, .otherMouseDragged,
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard
            let tap = CGEvent.tapCreate(
                tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: mask, callback: filterPointerEvent,
                userInfo: Unmanaged.passUnretained(self).toOpaque()),
            let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        else { throw .tapRefused }
        CGEvent.tapEnable(tap: tap, enable: false)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = tap
        self.source = source
    }

    func uninstall() {
        end()
        filter = ClickFilter()
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        source = nil
    }

    func begin() {
        isActive = true
        setTap(true)
    }

    func end() {
        setTracking(false)
        isActive = false
        if !filter.isWaitingForRelease { setTap(false) }
    }

    func setTracking(_ tracking: Bool) {
        guard tracking != isTracking else { return }
        isTracking = tracking
        CGAssociateMouseAndMouseCursorPosition(tracking ? 0 : 1)
    }

    fileprivate func shouldSwallow(_ type: CGEventType, button: Int) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            Log.input.notice("Pointer tap was disabled by macOS")
            // Events were missed, so a remembered press may already be over.
            filter = ClickFilter()
            if isActive { setTap(true) }
            return false
        }
        guard let event = ClickFilter.PointerEvent(type, button: button) else { return false }
        let swallow = filter.shouldSwallow(event, isTracking: isTracking)
        if !isActive, !filter.isWaitingForRelease { setTap(false) }
        return swallow
    }

    private func setTap(_ enabled: Bool) {
        if let tap { CGEvent.tapEnable(tap: tap, enable: enabled) }
    }
}

extension ClickFilter.PointerEvent {
    init?(_ type: CGEventType, button: Int) {
        switch type {
        case .mouseMoved: self = .moved
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: self = .down(button: button)
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: self = .dragged(button: button)
        case .leftMouseUp, .rightMouseUp, .otherMouseUp: self = .up(button: button)
        default: return nil
        }
    }
}

/// Runs on the main run loop, where the tap's source was added.
private func filterPointerEvent(
    _ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent, _ context: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let context else { return Unmanaged.passUnretained(event) }
    let address = UInt(bitPattern: context)
    let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
    let swallow = MainActor.assumeIsolated {
        guard let pointer = UnsafeRawPointer(bitPattern: address) else { return false }
        return Unmanaged<PointerGuard>.fromOpaque(pointer).takeUnretainedValue()
            .shouldSwallow(type, button: button)
    }
    return swallow ? nil : Unmanaged.passUnretained(event)
}
