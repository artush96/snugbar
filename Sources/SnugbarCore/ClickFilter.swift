/// Decides which pointer events the pad keeps for itself.
///
/// A press and its release are always treated alike. Otherwise an app would see a button go down
/// and never come up, or the reverse.
public struct ClickFilter: Sendable {
    public enum PointerEvent: Equatable, Sendable {
        case moved
        case down(button: Int)
        case dragged(button: Int)
        case up(button: Int)
    }

    private var held: Set<Int> = []

    public init() {}

    /// True while a swallowed press still waits for its release.
    public var isWaitingForRelease: Bool { !held.isEmpty }

    public mutating func shouldSwallow(_ event: PointerEvent, isTracking: Bool) -> Bool {
        switch event {
        case .moved:
            return isTracking
        case .down(let button):
            if isTracking { held.insert(button) }
            return isTracking
        case .dragged(let button):
            return held.contains(button)
        case .up(let button):
            return held.remove(button) != nil
        }
    }
}
