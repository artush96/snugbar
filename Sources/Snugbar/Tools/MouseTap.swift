import AppKit
import SnugbarCore

/// The few facts of a mouse event that the rules need.
enum MouseEvent: Equatable, Sendable {
    /// macOS switched the tap off.
    case disabled
    case wheel(down: WheelAmount, sideways: WheelAmount)
    case down(Int)
    case dragged(Int)
    case up(Int)
    /// From a trackpad, a Magic Mouse or another program.
    case other
}

enum MouseDecision: Equatable, Sendable {
    case pass, swallow
    case scroll(down: WheelAmount, sideways: WheelAmount)
}

@MainActor
protocol MouseTapping: AnyObject {
    /// - Returns: false when macOS refused.
    func start(_ decide: @escaping @MainActor (MouseEvent) -> MouseDecision) -> Bool
    func stop()
}

/// Sees wheel turns and extra buttons after the pad's own tap, so what the pad takes away never gets here.
/// It answers at once and never waits. If it stalls, macOS turns it off by itself and the mouse works as usual.
final class MouseTap: MouseTapping {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var decide: (@MainActor (MouseEvent) -> MouseDecision)?

    func start(_ decide: @escaping @MainActor (MouseEvent) -> MouseDecision) -> Bool {
        stop()
        let types: [CGEventType] = [.scrollWheel, .otherMouseDown, .otherMouseDragged, .otherMouseUp]
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: types.reduce(0) { $0 | (1 << $1.rawValue) }, callback: filterMouseEvent,
                userInfo: Unmanaged.passUnretained(self).toOpaque()),
            let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        else { return false }
        self.decide = decide
        self.tap = tap
        self.source = source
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
        decide = nil
    }

    fileprivate func answer(_ event: MouseEvent) -> MouseDecision {
        if event == .disabled, let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        return decide?(event) ?? .pass
    }
}

extension MouseEvent {
    init(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            self = .disabled
            return
        }
        // Another program made it, for example a remote control app that already did what it wanted.
        guard event.getIntegerValueField(.eventSourceUnixProcessID) == 0 else {
            self = .other
            return
        }
        let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        switch type {
        case .scrollWheel where event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0:
            self = .wheel(down: event.wheel(isSideways: false), sideways: event.wheel(isSideways: true))
        case .otherMouseDown: self = .down(button)
        case .otherMouseDragged: self = .dragged(button)
        case .otherMouseUp: self = .up(button)
        default: self = .other
        }
    }
}

extension CGEvent {
    func wheel(isSideways: Bool) -> WheelAmount {
        WheelAmount(
            lines: getIntegerValueField(
                isSideways ? .scrollWheelEventDeltaAxis2 : .scrollWheelEventDeltaAxis1),
            points: getIntegerValueField(
                isSideways ? .scrollWheelEventPointDeltaAxis2 : .scrollWheelEventPointDeltaAxis1),
            fixed: getDoubleValueField(
                isSideways ? .scrollWheelEventFixedPtDeltaAxis2 : .scrollWheelEventFixedPtDeltaAxis1))
    }

    /// The lines must come first: setting them makes macOS work out the other two again.
    func setWheel(_ amount: WheelAmount, isSideways: Bool) {
        setIntegerValueField(
            isSideways ? .scrollWheelEventDeltaAxis2 : .scrollWheelEventDeltaAxis1, value: amount.lines)
        setIntegerValueField(
            isSideways ? .scrollWheelEventPointDeltaAxis2 : .scrollWheelEventPointDeltaAxis1,
            value: amount.points)
        setDoubleValueField(
            isSideways ? .scrollWheelEventFixedPtDeltaAxis2 : .scrollWheelEventFixedPtDeltaAxis1,
            value: amount.fixed)
    }
}

/// Runs on the main run loop, where the tap's source was added.
private func filterMouseEvent(
    _ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent, _ context: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let context else { return Unmanaged.passUnretained(event) }
    let address = UInt(bitPattern: context)
    let facts = MouseEvent(type, event)
    let decision = MainActor.assumeIsolated {
        guard let pointer = UnsafeRawPointer(bitPattern: address) else { return MouseDecision.pass }
        return Unmanaged<MouseTap>.fromOpaque(pointer).takeUnretainedValue().answer(facts)
    }
    switch decision {
    case .pass: break
    case .swallow: return nil
    case .scroll(let down, let sideways):
        event.setWheel(down, isSideways: false)
        event.setWheel(sideways, isSideways: true)
    }
    return Unmanaged.passUnretained(event)
}
