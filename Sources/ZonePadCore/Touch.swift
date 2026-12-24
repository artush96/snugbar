public struct Touch: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case hovering
        case began
        case touching
        case ended

        /// Maps the raw state number reported by the trackpad driver.
        public init(driverState: Int) {
            switch driverState {
            case 1, 2: self = .hovering
            case 3: self = .began
            case 4: self = .touching
            default: self = .ended
            }
        }

        var isContact: Bool { self == .began || self == .touching }
    }

    public let id: Int
    public let phase: Phase
    public let x: Double
    public let y: Double

    public init(id: Int, phase: Phase, x: Double, y: Double) {
        self.id = id
        self.phase = phase
        self.x = x
        self.y = y
    }
}
