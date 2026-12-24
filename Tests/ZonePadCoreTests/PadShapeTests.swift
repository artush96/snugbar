import Testing

@testable import ZonePadCore

struct PadShapeTests {
    @Test func widthsNeverOverlapOrLeaveTheGrid() {
        #expect(PadShape(grid: .small).widths == [1, 1, 1, 1, 1, 1])
        #expect(PadShape(grid: .small, widths: [2, 2, 2, 1, 3, 1]).widths == [2, 0, 1, 1, 2, 0])
        #expect(PadShape(grid: .small, widths: [-4, 99]).widths == [1, 2, 0, 1, 1, 1])
        #expect(PadShape(grid: .medium, widths: [4]).visibleZones == [0, 4, 5, 6, 7])
    }

    @Test func hiddenPlacesBelongToTheZoneCoveringThem() {
        let shape = PadShape(grid: .medium, widths: [1, 3])
        #expect((0..<8).map(shape.owner) == [0, 1, 1, 1, 4, 5, 6, 7])
        #expect(shape.owner(of: 11) == 7)
        #expect(shape.zone(x: 0.99, y: 0.9) == 1)
        #expect(shape.maxWidth(at: 5) == 3)
    }

    @Test func aFingerOnTheBorderOfAWideZoneDoesNotFlicker() {
        let shape = PadShape(grid: .large, widths: [2])
        #expect(shape.zone(x: 0.505, y: 0.9) == 2)
        #expect(shape.zone(x: 0.505, y: 0.9, current: 0) == 0)
    }
}
