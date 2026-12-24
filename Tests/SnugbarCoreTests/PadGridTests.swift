import Testing

@testable import SnugbarCore

struct PadGridTests {
    let grid = PadGrid(columns: 4, rows: 3)

    @Test func cornersMapToCornerZones() {
        #expect(grid.zone(x: 0, y: 1) == 0)
        #expect(grid.zone(x: 1, y: 1) == 3)
        #expect(grid.zone(x: 0, y: 0) == 8)
        #expect(grid.zone(x: 1, y: 0) == 11)
    }

    @Test func everyZoneIsReachableFromItsCentre() {
        for zone in 0..<grid.zoneCount {
            let x = (Double(zone % 4) + 0.5) / 4
            let y = 1 - (Double(zone / 4) + 0.5) / 3
            #expect(grid.zone(x: x, y: y) == zone)
        }
    }

    @Test func badCoordinatesStayInsideTheGrid() {
        for value in [-5, 5, Double.nan, .infinity, -.infinity] {
            #expect((0..<12).contains(grid.zone(x: value, y: value)))
        }
    }

    @Test func aFingerRestingOnABorderDoesNotFlicker() {
        #expect(grid.zone(x: 0.255, y: 0.9) == 1)
        #expect(grid.zone(x: 0.255, y: 0.9, current: 0) == 0)
        #expect(grid.zone(x: 0.30, y: 0.9, current: 0) == 1)
    }
}
