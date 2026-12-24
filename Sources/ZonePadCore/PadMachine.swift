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
        /// One finger is sliding along an edge. `y` is where the last step was counted.
        case sliding(touch: Int, edge: PadEdge, y: Double)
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
        /// Positive steps go up.
        case slid(PadEdge, steps: Int)
    }

    /// Distance for a swipe, as a share of the trackpad's width: about 14 mm.
    static let swipeDistance = 0.1
    /// The trackpad is about 0.6 times as tall as it is wide, so the same distance is a larger share of y.
    static let heightToWidth = 0.6
    /// How much stronger one direction must be than the other.
    static let swipeDominance = 1.5

    /// How far in an edge reaches, as a share of the trackpad's width: about 7 mm.
    static let edgeWidth = 0.05
    /// Distance, as a share of the height, that turns a touch on an edge into a slide: about 6 mm.
    static let slideStart = 0.07
    /// One step of volume or brightness: about 4 mm. The whole edge covers macOS's 16 steps.
    static let slideStep = 0.05

    /// The edges that work as sliders.
    public var edges: Set<PadEdge> = []
    public private(set) var state: State = .idle
    public private(set) var shape: PadShape

    /// Touches seen approaching or landing during this hold. Others were already resting there.
    private var fresh: Set<Int> = []
    /// Where the tracked finger landed, while it can still become a slide.
    private var landing: (edge: PadEdge, y: Double)?

    public init(shape: PadShape) {
        self.shape = shape
    }

    /// True while one finger is busy, so the pointer must stay still.
    public var isTracking: Bool {
        switch state {
        case .tracking, .sliding: true
        case .idle, .armed, .swiping, .yielded, .cancelled: false
        }
    }

    public var isPadActive: Bool {
        switch state {
        case .armed, .tracking, .sliding, .swiping, .yielded: true
        case .idle, .cancelled: false
        }
    }

    /// Abandons a choice in progress, because its zone number no longer means the same.
    public mutating func setShape(_ shape: PadShape) {
        self.shape = shape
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
        case .sliding(let id, let edge, let y):
            return slide(id, along: edge, from: y, contacts: contacts)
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
        landing = edge(at: first.x).map { ($0, first.y) }
        let zone = shape.zone(x: first.x, y: first.y)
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
        if let landing {
            if edge(at: finger.x, slack: Self.edgeWidth) != landing.edge {
                self.landing = nil
            } else if abs(finger.y - landing.y) >= Self.slideStart {
                state = .sliding(touch: id, edge: landing.edge, y: finger.y)
                return .slid(landing.edge, steps: finger.y > landing.y ? 1 : -1)
            }
        }
        let next = shape.zone(x: finger.x, y: finger.y, current: zone)
        guard next != zone else { return nil }
        state = .tracking(touch: id, zone: next)
        return .entered(zone: next)
    }

    /// Lifting ends a slide without running the zone underneath.
    private mutating func slide(_ id: Int, along edge: PadEdge, from y: Double, contacts: [Touch]) -> Event? {
        guard let finger = contacts.first else {
            state = .armed
            return nil
        }
        guard contacts.count == 1, finger.id == id else {
            state = .yielded
            return nil
        }
        let steps = Int((finger.y - y) / Self.slideStep)
        guard steps != 0 else { return nil }
        state = .sliding(touch: id, edge: edge, y: y + Double(steps) * Self.slideStep)
        return .slid(edge, steps: steps)
    }

    private func edge(at x: Double, slack: Double = 0) -> PadEdge? {
        let width = Self.edgeWidth + slack
        let edge: PadEdge? = x <= width ? .left : x >= 1 - width ? .right : nil
        return edge.flatMap { edges.contains($0) ? $0 : nil }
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
