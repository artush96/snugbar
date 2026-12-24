import Foundation

/// The rules for one hold of the activation key. See docs/01-hold-pad.md for the state table.
public struct PadMachine: Sendable {
    public enum State: Equatable, Sendable {
        /// The key is up.
        case idle
        /// The key is held and no finger is choosing a zone.
        case armed
        /// One finger is choosing a zone.
        case tracking(touch: Int, zone: Int)
        /// Two fingers are down and may turn into a swipe.
        case swiping(touches: Set<Int>, startX: Double, startY: Double)
        /// Nothing more happens until all fingers are lifted.
        case yielded
        /// Another key was pressed: do nothing until the activation key is released.
        case cancelled
    }

    public enum Event: Equatable, Sendable {
        case entered(zone: Int)
        case fired(zone: Int)
        case swiped(SwipeDirection)
    }

    /// Distance for a swipe, as a share of the trackpad's width: about 14 mm.
    static let swipeDistance = 0.1
    /// The trackpad is about 0.6 times as tall as it is wide, so the same distance is a larger share of y.
    static let heightToWidth = 0.6
    /// How much stronger one direction must be than the other.
    static let swipeDominance = 1.5

    public private(set) var state: State = .idle
    public private(set) var grid: PadGrid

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
        case .armed, .tracking, .swiping, .yielded: true
        case .idle, .cancelled: false
        }
    }

    /// Changing the grid abandons a choice in progress, because its zone number no longer means the same.
    public mutating func setGrid(_ grid: PadGrid) {
        self.grid = grid
        if isTracking { state = .yielded }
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
        let down = frame.filter(\.phase.isContact)
        let contacts = down.filter { fresh.contains($0.id) }
        defer { fresh.formIntersection(frame.filter { $0.phase != .ended }.map(\.id)) }

        switch state {
        case .idle, .cancelled:
            return nil
        case .yielded:
            if contacts.isEmpty { state = .armed }
            return nil
        case .armed:
            return start(contacts: contacts, down: down)
        case .tracking(let id, let zone):
            return track(id, in: zone, contacts: contacts)
        case .swiping(let ids, let startX, let startY):
            return swipe(ids, startX: startX, startY: startY, down: down)
        }
    }

    private mutating func start(contacts: [Touch], down: [Touch]) -> Event? {
        // Two fingers already resting when the key went down may still swipe.
        if contacts.count == 2 || (contacts.isEmpty && down.count == 2) {
            beginSwipe(contacts.isEmpty ? down : contacts)
            return nil
        }
        guard let first = contacts.first else { return nil }
        guard contacts.count == 1 else {
            state = .yielded
            return nil
        }
        let zone = grid.zone(x: first.x, y: first.y)
        state = .tracking(touch: first.id, zone: zone)
        return .entered(zone: zone)
    }

    private mutating func track(_ id: Int, in zone: Int, contacts: [Touch]) -> Event? {
        guard contacts.allSatisfy({ $0.id == id }) else {
            if contacts.count == 2 { beginSwipe(contacts) } else { state = .yielded }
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

    private mutating func beginSwipe(_ touches: [Touch]) {
        let ids = Set(touches.map(\.id))
        fresh.formUnion(ids)
        state = .swiping(
            touches: ids, startX: Self.mean(touches.map(\.x)), startY: Self.mean(touches.map(\.y)))
    }

    /// One swipe per touch: lift the fingers to swipe again.
    private mutating func swipe(_ ids: Set<Int>, startX: Double, startY: Double, down: [Touch]) -> Event? {
        let fingers = down.filter { ids.contains($0.id) }
        guard fingers.count == 2, down.allSatisfy({ ids.contains($0.id) || !fresh.contains($0.id) }) else {
            state = fingers.isEmpty ? .armed : .yielded
            return nil
        }
        let dx = Self.mean(fingers.map(\.x)) - startX
        let dy = (Self.mean(fingers.map(\.y)) - startY) * Self.heightToWidth
        guard max(abs(dx), abs(dy)) >= Self.swipeDistance else { return nil }
        if abs(dx) >= abs(dy) * Self.swipeDominance {
            state = .yielded
            return .swiped(dx < 0 ? .left : .right)
        }
        if abs(dy) >= abs(dx) * Self.swipeDominance {
            state = .yielded
            return .swiped(dy > 0 ? .up : .down)
        }
        return nil
    }

    private static func mean(_ values: [Double]) -> Double {
        values.reduce(0, +) / Double(values.count)
    }
}
