/// Keeps a layout swipe from also scrolling the page underneath.
///
/// A trackpad scroll is one gesture followed by a glide. Whoever owns the start owns the glide too,
/// even when the key is released in between.
public struct ScrollFilter: Sendable {
    public enum Phase: Equatable, Sendable {
        /// A mouse wheel, which has no phases.
        case wheel
        case began
        case moving
        case ended
        case gliding
        case glideEnded
    }

    public enum Decision: Equatable, Sendable {
        case pass
        case swallow
        case removeHorizontal
        case removeVertical
    }

    public private(set) var isCapturing = false

    public init() {}

    public mutating func decide(_ phase: Phase, isPadActive: Bool, axis: SwipeSettings.Axis) -> Decision {
        if phase == .wheel { return .pass }
        if phase == .began { isCapturing = isPadActive && axis != .off }
        guard isCapturing else { return .pass }
        if phase == .glideEnded { isCapturing = false }
        switch axis {
        case .both: return .swallow
        case .horizontal: return .removeHorizontal
        case .vertical: return .removeVertical
        case .off: return .pass
        }
    }

    public mutating func reset() {
        isCapturing = false
    }
}
