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
        /// One finger is on a button of a control pad.
        case pressing(Landing, zone: Int)
        /// One finger is on a slider of a control pad and hasn't moved far yet.
        case gripping(Landing, edge: PadEdge)
        /// One finger is sliding along an edge. `place` is where on it the last step was counted.
        /// `away` is when it moved to the middle, where holding cancels the slide.
        case sliding(touch: Int, edge: PadEdge, step: Double, place: Double, away: Double?)
        /// Two fingers are down and may turn into a swipe.
        case swiping(touches: Set<Int>, startX: Double, startY: Double)
        /// Nothing more happens until all fingers are lifted.
        case yielded
        /// Another key was pressed: do nothing until the activation key is released.
        case cancelled
    }

    /// Where and when a finger came down on a control pad.
    public struct Landing: Equatable, Sendable {
        let touch: Int
        let x: Double
        let y: Double
        let time: Double
    }

    public enum Event: Equatable, Sendable {
        case entered(zone: Int)
        case fired(zone: Int)
        case swiped(SwipeDirection)
        /// Positive steps go up or right.
        case slid(PadEdge, steps: Int)
        /// The sliding finger moved to the middle. Holding it there cancels.
        case leftSlider(PadEdge)
        /// It came back in time, and the slide goes on.
        case returnedToSlider(PadEdge)
        case cancelledSlide(PadEdge)
        /// A tap on the button at one end of a media slider.
        case skipped(PadEdge, forward: Bool)
    }

    /// Distance for a swipe, as a share of the trackpad's width: about 14 mm.
    static let swipeDistance = 0.1
    /// The trackpad is about 0.6 times as tall as it is wide, so the same distance is a larger share of y.
    static let heightToWidth = 0.6
    /// How much stronger one direction must be than the other.
    static let swipeDominance = 1.5

    /// How far in an edge reaches, as a share of the trackpad's width: about 7 mm.
    static let edgeWidth = 0.05
    /// Distance, as a share of the width, that turns a touch on an edge into a slide: about 6 mm.
    static let slideStart = 0.042

    /// On a control pad, a finger that moves this far from a button is steering the pointer: about 6 mm.
    static let buttonSlack = 0.04
    /// A finger that rests this long, in seconds, without sliding is not using the control pad.
    static let restLimit = 0.8

    /// How far past its slider a finger must move to cancel, as a share of the width: about 10 mm, so that a crooked
    /// slide doesn't count.
    static let awayDistance = 0.07
    /// It counts as back when it is this much closer, so it can't flicker between the two.
    static let awaySlack = 0.02
    /// How long it must hold there, in seconds.
    public static let cancelHold = 0.6

    /// Two fingers change the layout. Off while a control pad is always on, so scrolling stays normal.
    public var allowsSwipes = true
    /// Fingers that land before this time are ignored on a control pad, for example while typing.
    public var quietUntil = 0.0
    /// The edges of a grid that work as sliders.
    public var edges: [PadEdge: EdgeSlider] = [:]
    public private(set) var state: State = .idle
    public private(set) var surface: PadSurface

    /// Touches seen approaching or landing during this hold. Others were already resting there.
    private var fresh: Set<Int> = []
    /// Where the tracked finger landed, while it can still become a slide.
    private var landing: (edge: PadEdge, y: Double)?

    public init(surface: PadSurface) {
        self.surface = surface
    }

    /// True while one finger is busy, so the pointer must stay still.
    public var isTracking: Bool {
        switch state {
        case .tracking, .pressing, .gripping, .sliding: true
        case .idle, .armed, .swiping, .yielded, .cancelled: false
        }
    }

    public var isPadActive: Bool {
        switch state {
        case .armed, .tracking, .pressing, .gripping, .sliding, .swiping, .yielded: true
        case .idle, .cancelled: false
        }
    }

    /// Abandons a choice in progress, because its zone number no longer means the same.
    public mutating func setSurface(_ surface: PadSurface) {
        self.surface = surface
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

    /// Lets go of a finger that only rests on a control pad. Call it now and then while `isTracking`.
    public mutating func expire(at time: Double) {
        switch state {
        case .pressing(let landing, _), .gripping(let landing, _):
            if time - landing.time > Self.restLimit { state = .yielded }
        default: break
        }
    }

    /// Forgets all fingers, for when the trackpad stops reporting.
    public mutating func forgetTouches() {
        fresh = []
        if isPadActive { state = .armed }
    }

    /// - Parameter time: seconds on any steady clock.
    public mutating func touches(_ frame: [Touch], at time: Double = 0) -> Event? {
        expire(at: time)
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
            return start(contacts: contacts, down: down, time: time)
        case .tracking(let id, let zone):
            return track(id, in: zone, contacts: contacts)
        case .pressing(let landing, let zone):
            return press(landing, on: zone, contacts: contacts)
        case .gripping(let landing, let edge):
            return grip(landing, on: edge, contacts: contacts)
        case .sliding(let id, let edge, let step, let place, let away):
            return slide(
                id, along: edge, step: step, from: place, away: away, contacts: contacts, time: time)
        case .swiping(let ids, let startX, let startY):
            return swipe(ids, startX: startX, startY: startY, down: down)
        }
    }

    private mutating func start(contacts: [Touch], down: [Touch], time: Double) -> Event? {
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
        guard case .grid(let shape) = surface else { return land(first, time: time) }
        landing = edge(at: first.x).map { ($0, first.y) }
        let zone = shape.zone(x: first.x, y: first.y)
        state = .tracking(touch: first.id, zone: zone)
        return .entered(zone: zone)
    }

    /// A finger that lands in the middle keeps the whole trackpad for itself until it lifts.
    private mutating func land(_ finger: Touch, time: Double) -> Event? {
        state = .yielded
        guard case .controls(let shape) = surface, time >= quietUntil else { return nil }
        let landing = Landing(touch: finger.id, x: finger.x, y: finger.y, time: time)
        switch shape.part(x: finger.x, y: finger.y) {
        case .trackpad: return nil
        case .slider(let edge):
            state = .gripping(landing, edge: edge)
            return nil
        case .button(let zone):
            state = .pressing(landing, zone: zone)
            return .entered(zone: zone)
        }
    }

    private mutating func press(_ landing: Landing, on zone: Int, contacts: [Touch]) -> Event? {
        guard !contacts.isEmpty else {
            state = .armed
            return .fired(zone: zone)
        }
        guard let finger = only(landing.touch, in: contacts) else { return nil }
        let dy = (finger.y - landing.y) * Self.heightToWidth
        if (finger.x - landing.x).magnitude > Self.buttonSlack || dy.magnitude > Self.buttonSlack {
            state = .yielded
        }
        return nil
    }

    private mutating func grip(_ landing: Landing, on edge: PadEdge, contacts: [Touch]) -> Event? {
        guard !contacts.isEmpty else {
            state = .armed
            guard case .controls(let shape) = surface else { return nil }
            return shape.skip(on: edge, x: landing.x, y: landing.y).map { .skipped(edge, forward: $0) }
        }
        guard let finger = only(landing.touch, in: contacts) else { return nil }
        let dx = (finger.x - landing.x).magnitude
        let dy = (finger.y - landing.y).magnitude * Self.heightToWidth
        if (edge.isHorizontal ? dy : dx) > Self.buttonSlack {
            state = .yielded
        } else if (edge.isHorizontal ? dx : dy) >= Self.slideStart {
            let place = Self.place(of: finger.x, finger.y, on: edge)
            return beginSlide(finger, along: edge, up: place > Self.place(of: landing.x, landing.y, on: edge))
        }
        return nil
    }

    /// The finger being followed, or nil after handing over to a swipe or the system.
    private mutating func only(_ id: Int, in contacts: [Touch]) -> Touch? {
        if contacts.count == 1, let finger = contacts.first, finger.id == id { return finger }
        if contacts.count == 2 { beginSwipe(contacts) } else { state = .yielded }
        return nil
    }

    private mutating func track(_ id: Int, in zone: Int, contacts: [Touch]) -> Event? {
        guard case .grid(let shape) = surface else {
            state = .yielded
            return nil
        }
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
            } else if abs(finger.y - landing.y) * Self.heightToWidth >= Self.slideStart {
                return beginSlide(finger, along: landing.edge, up: finger.y > landing.y)
            }
        }
        let next = shape.zone(x: finger.x, y: finger.y, current: zone)
        guard next != zone else { return nil }
        state = .tracking(touch: id, zone: next)
        return .entered(zone: next)
    }

    private mutating func beginSlide(_ finger: Touch, along edge: PadEdge, up: Bool) -> Event {
        state = .sliding(
            touch: finger.id, edge: edge, step: slider(on: edge).step,
            place: Self.place(of: finger.x, finger.y, on: edge), away: nil)
        return .slid(edge, steps: up ? 1 : -1)
    }

    /// Lifting ends a slide without running the zone underneath.
    private mutating func slide(
        _ id: Int, along edge: PadEdge, step: Double, from place: Double, away: Double?, contacts: [Touch],
        time: Double
    ) -> Event? {
        guard let finger = contacts.first else {
            state = .armed
            return nil
        }
        guard contacts.count == 1, finger.id == id else {
            state = .yielded
            return nil
        }
        let now = Self.place(of: finger.x, finger.y, on: edge)
        if isAway(finger, from: edge, slack: away == nil ? 0 : Self.awaySlack) {
            guard let away else {
                state = .sliding(touch: id, edge: edge, step: step, place: now, away: time)
                return .leftSlider(edge)
            }
            guard time - away >= Self.cancelHold else { return nil }
            state = .yielded
            return .cancelledSlide(edge)
        }
        if away != nil {
            // Counts from here, so coming back at another place changes nothing by itself.
            state = .sliding(touch: id, edge: edge, step: step, place: now, away: nil)
            return .returnedToSlider(edge)
        }
        let steps = Int((now - place) / step)
        guard steps != 0 else { return nil }
        state = .sliding(
            touch: id, edge: edge, step: step, place: place + Double(steps) * step, away: nil)
        return .slid(edge, steps: steps)
    }

    private func isAway(_ finger: Touch, from edge: PadEdge, slack: Double) -> Bool {
        let depth =
            switch edge {
            case .left: finger.x
            case .right: 1 - finger.x
            case .bottom: finger.y * Self.heightToWidth
            case .top: (1 - finger.y) * Self.heightToWidth
            }
        var slider = Self.edgeWidth
        if case .controls(let shape) = surface {
            slider = shape.thickness(of: edge) * (edge.isHorizontal ? Self.heightToWidth : 1)
        }
        return depth > slider + Self.awayDistance - slack
    }

    private static func place(of x: Double, _ y: Double, on edge: PadEdge) -> Double {
        edge.isHorizontal ? x : y
    }

    private func slider(on edge: PadEdge) -> EdgeSlider {
        if case .controls(let shape) = surface {
            if case .slider(let slider) = shape.edges[edge] { return slider }
            return .off
        }
        return edges[edge] ?? .off
    }

    private func edge(at x: Double, slack: Double = 0) -> PadEdge? {
        let width = Self.edgeWidth + slack
        let edge: PadEdge? = x <= width ? .left : x >= 1 - width ? .right : nil
        return edge.flatMap { edges[$0] == nil ? nil : $0 }
    }

    private mutating func beginSwipe(_ touches: [Touch]) {
        guard allowsSwipes else {
            state = .yielded
            return
        }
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
