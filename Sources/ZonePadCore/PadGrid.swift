/// How the trackpad is divided. Zones are numbered left to right, top to bottom.
public struct PadGrid: Equatable, Sendable {
    public let columns: Int
    public let rows: Int

    /// How far past an edge, as a share of one zone, a finger must go before the selection moves.
    /// Stops the highlight flickering when a finger rests on a border.
    static let edgeStickiness = 0.08

    public init(columns: Int, rows: Int) {
        precondition(columns > 0 && rows > 0, "A grid needs at least one zone")
        self.columns = columns
        self.rows = rows
    }

    public var zoneCount: Int { columns * rows }

    /// - Parameters:
    ///   - x: 0 (left) to 1 (right)
    ///   - y: 0 (bottom) to 1 (top), as the trackpad reports it
    ///   - current: the zone the finger is already in, if any
    public func zone(x: Double, y: Double, current: Int? = nil) -> Int {
        let across = Self.clamp(x) * Double(columns)
        let down = (1 - Self.clamp(y)) * Double(rows)
        if let current {
            let column = Double(current % columns)
            let row = Double(current / columns)
            let slack = Self.edgeStickiness
            if across >= column - slack, across <= column + 1 + slack,
                down >= row - slack, down <= row + 1 + slack
            {
                return current
            }
        }
        return min(Int(down), rows - 1) * columns + min(Int(across), columns - 1)
    }

    private static func clamp(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }
}
