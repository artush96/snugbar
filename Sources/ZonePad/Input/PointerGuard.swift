import AppKit
import ZonePadCore

/// Keeps the pointer still while a finger chooses a zone, and the page still while two fingers swipe.
///
/// The event tap is off except during a hold and the glide after a swipe. If ZonePad stalls, macOS
/// disables the tap by itself and the pointer works again.
@MainActor
final class PointerGuard {
    enum Failure: Error { case tapRefused }

    /// Longest time the tap may stay on after a hold to catch a glide.
    private static let glideLimit = Duration.seconds(3)

    /// The on and off switch of the system's event tap. Tests replace it.
    struct Switch {
        let set: (Bool) -> Void
        let isOn: () -> Bool
    }

    var swipeAxis = SwipeSettings.Axis.both
    var tapSwitch: Switch?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var clicks = ClickFilter()
    private var scrolls = ScrollFilter()
    private var glide: Task<Void, Never>?
    private var isActive = false
    private var isTracking = false

    func install() throws(Failure) {
        guard tap == nil else { return }
        let types: [CGEventType] = [
            .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .rightMouseDragged,
            .otherMouseDown, .otherMouseUp, .otherMouseDragged, .scrollWheel,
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
        tapSwitch = Switch(
            set: { CGEvent.tapEnable(tap: tap, enable: $0) }, isOn: { CGEvent.tapIsEnabled(tap: tap) })
        self.tap = tap
        self.source = source
    }

    func uninstall() {
        end()
        glide?.cancel()
        clicks = ClickFilter()
        scrolls.reset()
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tapSwitch = nil
        tap = nil
        source = nil
    }

    func begin() {
        glide?.cancel()
        isActive = true
        setTap(true)
    }

    func end() {
        setTracking(false)
        isActive = false
        turnOffWhenDone()
        guard scrolls.isCapturing else { return }
        glide = Task { [weak self] in
            try? await Task.sleep(for: Self.glideLimit)
            guard !Task.isCancelled, let self else { return }
            self.scrolls.reset()
            self.turnOffWhenDone()
        }
    }

    func setTracking(_ tracking: Bool) {
        guard tracking != isTracking else { return }
        isTracking = tracking
        CGAssociateMouseAndMouseCursorPosition(tracking ? 0 : 1)
    }

    func decide(_ event: TapEvent) -> ScrollFilter.Decision {
        defer { turnOffWhenDone() }
        switch event {
        case .disabled:
            // macOS also reports the times we turn the tap off ourselves. Only a tap that should be on matters.
            guard isActive || clicks.isWaitingForRelease || scrolls.isCapturing, tapSwitch?.isOn() == false
            else {
                return .pass
            }
            Log.input.notice("Pointer tap was disabled by macOS")
            // Events were missed, so a remembered press or glide may already be over.
            clicks = ClickFilter()
            scrolls.reset()
            if isActive { setTap(true) }
            return .pass
        case .pointer(let event):
            return clicks.shouldSwallow(event, isTracking: isTracking) ? .swallow : .pass
        case .scroll(let phase):
            return scrolls.decide(phase, isPadActive: isActive, axis: swipeAxis)
        case .other:
            return .pass
        }
    }

    private func turnOffWhenDone() {
        if !isActive, !clicks.isWaitingForRelease, !scrolls.isCapturing { setTap(false) }
    }

    private func setTap(_ enabled: Bool) {
        // Turning off a tap that is already off makes macOS report it again, which would never end.
        guard let tapSwitch, tapSwitch.isOn() != enabled else { return }
        tapSwitch.set(enabled)
    }
}

/// The few facts the filters need, copied out of the system event.
enum TapEvent: Equatable, Sendable {
    case disabled
    case pointer(ClickFilter.PointerEvent)
    case scroll(ScrollFilter.Phase)
    case other

    init(_ type: CGEventType, _ event: CGEvent) {
        let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput: self = .disabled
        case .mouseMoved: self = .pointer(.moved)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: self = .pointer(.down(button: button))
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            self = .pointer(.dragged(button: button))
        case .leftMouseUp, .rightMouseUp, .otherMouseUp: self = .pointer(.up(button: button))
        case .scrollWheel:
            self = .scroll(
                ScrollFilter.Phase(
                    scroll: event.getIntegerValueField(.scrollWheelEventScrollPhase),
                    momentum: event.getIntegerValueField(.scrollWheelEventMomentumPhase)))
        default: self = .other
        }
    }
}

extension ScrollFilter.Phase {
    /// Raw values of CGScrollPhase and CGMomentumScrollPhase.
    init(scroll: Int64, momentum: Int64) {
        switch (scroll, momentum) {
        case (_, 3): self = .glideEnded
        case (_, 1...): self = .gliding
        case (0, _): self = .wheel
        case (1, _), (128, _): self = .began
        case (4, _), (8, _): self = .ended
        default: self = .moving
        }
    }
}

extension CGEvent {
    func removeScroll(horizontal: Bool) {
        let fields: [CGEventField] =
            horizontal
            ? [
                .scrollWheelEventDeltaAxis2, .scrollWheelEventPointDeltaAxis2,
                .scrollWheelEventFixedPtDeltaAxis2,
            ]
            : [
                .scrollWheelEventDeltaAxis1, .scrollWheelEventPointDeltaAxis1,
                .scrollWheelEventFixedPtDeltaAxis1,
            ]
        for field in fields { setIntegerValueField(field, value: 0) }
    }
}

/// Runs on the main run loop, where the tap's source was added.
private func filterPointerEvent(
    _ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent, _ context: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let context else { return Unmanaged.passUnretained(event) }
    let address = UInt(bitPattern: context)
    let facts = TapEvent(type, event)
    let decision = MainActor.assumeIsolated {
        guard let pointer = UnsafeRawPointer(bitPattern: address) else { return ScrollFilter.Decision.pass }
        return Unmanaged<PointerGuard>.fromOpaque(pointer).takeUnretainedValue().decide(facts)
    }
    switch decision {
    case .pass: break
    case .swallow: return nil
    case .removeHorizontal: event.removeScroll(horizontal: true)
    case .removeVertical: event.removeScroll(horizontal: false)
    }
    return Unmanaged.passUnretained(event)
}
