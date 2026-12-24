/// A grid in which some zones are wider than one column.
public struct PadShape: Equatable, Sendable {
    public let grid: PadGrid
    /// Columns each zone really covers. Zero means a wider zone to its left hides it.
    public let widths: [Int]

    /// - Parameter widths: the wishes, zone by zone. Zones further left win, and none crosses the right edge.
    public init(grid: PadGrid, widths wanted: [Int] = []) {
        var widths = Array(repeating: 0, count: grid.zoneCount)
        for row in 0..<grid.rows {
            var column = 0
            while column < grid.columns {
                let index = row * grid.columns + column
                let wish = wanted.indices.contains(index) ? wanted[index] : 1
                widths[index] = min(max(wish, 1), grid.columns - column)
                column += widths[index]
            }
        }
        self.grid = grid
        self.widths = widths
    }

    public var visibleZones: [Int] { widths.indices.filter { widths[$0] > 0 } }

    /// The zone that covers this place: itself, or the wider one hiding it.
    public func owner(of index: Int) -> Int {
        var owner = min(max(index, 0), widths.count - 1)
        while widths[owner] == 0 { owner -= 1 }
        return owner
    }

    /// The widest a zone at this place can be.
    public func maxWidth(at index: Int) -> Int { grid.columns - index % grid.columns }

    /// See `PadGrid.zone`.
    public func zone(x: Double, y: Double, current: Int? = nil) -> Int {
        owner(of: grid.zone(x: x, y: y, current: current, width: current.map { widths[$0] } ?? 1))
    }
}
