import Testing

@testable import ZonePadCore

struct ScrollFilterTests {
    @Test func swallowsTheSwipeAndItsGlideAfterTheKeyIsReleased() {
        var filter = ScrollFilter()
        #expect(filter.decide(.began, isPadActive: true, axis: .both) == .swallow)
        #expect(filter.decide(.moving, isPadActive: true, axis: .both) == .swallow)
        #expect(filter.decide(.ended, isPadActive: false, axis: .both) == .swallow)
        #expect(filter.decide(.gliding, isPadActive: false, axis: .both) == .swallow)
        #expect(filter.decide(.glideEnded, isPadActive: false, axis: .both) == .swallow)
        #expect(!filter.isCapturing)
        #expect(filter.decide(.began, isPadActive: false, axis: .both) == .pass)
    }

    @Test func leavesAScrollThatStartedBeforeTheHold() {
        var filter = ScrollFilter()
        #expect(filter.decide(.began, isPadActive: false, axis: .both) == .pass)
        #expect(filter.decide(.moving, isPadActive: true, axis: .both) == .pass)
        #expect(filter.decide(.gliding, isPadActive: true, axis: .both) == .pass)
    }

    @Test func aNewScrollEndsACaptureThatNeverGlided() {
        var filter = ScrollFilter()
        _ = filter.decide(.began, isPadActive: true, axis: .both)
        _ = filter.decide(.ended, isPadActive: false, axis: .both)
        #expect(filter.decide(.began, isPadActive: false, axis: .both) == .pass)
        #expect(filter.decide(.moving, isPadActive: false, axis: .both) == .pass)
    }

    @Test func theUnusedDirectionStillScrolls() {
        var filter = ScrollFilter()
        #expect(filter.decide(.began, isPadActive: true, axis: .horizontal) == .removeHorizontal)
        #expect(filter.decide(.began, isPadActive: true, axis: .vertical) == .removeVertical)
        #expect(filter.decide(.began, isPadActive: true, axis: .off) == .pass)
    }

    @Test func aMouseWheelAlwaysWorks() {
        var filter = ScrollFilter()
        _ = filter.decide(.began, isPadActive: true, axis: .both)
        #expect(filter.decide(.wheel, isPadActive: true, axis: .both) == .pass)
    }
}
