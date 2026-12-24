/// The rules for one hold of the activation key. See docs/01-hold-pad.md for the state table.
public struct PadMachine: Sendable {
    public enum State: Equatable, Sendable {
        /// The key is up.
        case idle
        /// The key is held and no finger is choosing a zone.
        case armed
        /// One finger is choosing a zone.
        case tracking(touch: Int, zone: Int)
        /// More than one finger is down: the gesture belongs to macOS until all are lifted.
        case yielded
        /// Another key was pressed: do nothing until the activation key is released.
        case cancelled
    }

    public enum Event: Equatable, Sendable {
        case entered(zone: Int)
        case fired(zone: Int)
    }

    public private(set) var state: State = .idle
    public let grid: PadGrid

    /// Touches seen approaching or landing during this hold. Others were already resting there.
    private var fresh: Set<Int> = []

    public init(grid: PadGrid) {
        self.grid = grid
    }

    public var isTracking: Bool {
        if case .tracking = state { true } else { false }
    }

    public var isPadActive: Bool {
        switch state {
        case .armed, .tracking, .yielded: true
        case .idle, .cancelled: false
        }
    }

    public mutating func press() {
        guard state == .idle else { return }
        fresh = []
        state = .armed
    }

    /// Releasing the key while a finger is still down abandons the choice.
    public mutating func release() {
        fresh = []
        state = .idle
    }

    public mutating func otherKey() {
        guard state != .idle else { return }
        state = .cancelled
    }

    public mutating func touches(_ frame: [Touch]) -> Event? {
        guard isPadActive else { return nil }
        for touch in frame where touch.phase == .hovering || touch.phase == .began {
            fresh.insert(touch.id)
        }
        let contacts = frame.filter { $0.phase.isContact && fresh.contains($0.id) }
        defer { fresh.formIntersection(frame.filter { $0.phase != .ended }.map(\.id)) }

        switch state {
        case .idle, .cancelled:
            return nil
        case .yielded:
            if contacts.isEmpty { state = .armed }
            return nil
        case .armed:
            guard let first = contacts.first else { return nil }
            guard contacts.count == 1 else {
                state = .yielded
                return nil
            }
            let zone = grid.zone(x: first.x, y: first.y)
            state = .tracking(touch: first.id, zone: zone)
            return .entered(zone: zone)
        case .tracking(let id, let zone):
            guard contacts.allSatisfy({ $0.id == id }) else {
                state = .yielded
                return nil
            }
            guard let finger = contacts.first else {
                state = .armed
                return .fired(zone: zone)
            }
            let next = grid.zone(x: finger.x, y: finger.y, current: zone)
            guard next != zone else { return nil }
            state = .tracking(touch: id, zone: next)
            return .entered(zone: next)
        }
    }
}
