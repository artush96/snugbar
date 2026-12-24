import Testing

@testable import ZonePadCore

struct DeviceFilterTests {
    private func frame(_ phase: Touch.Phase) -> [Touch] { [Touch(id: 1, phase: phase, x: 0.5, y: 0.5)] }

    @Test func oneTrackpadAtATime() {
        var filter = DeviceFilter()
        #expect(filter.accepts(frame(.touching), from: 1) == true)
        #expect(filter.accepts(frame(.began), from: 2) == true)
        #expect(filter.accepts(frame(.touching), from: 1) == false)
        #expect(filter.accepts(frame(.began), from: 1) == false)
        #expect(filter.accepts(frame(.touching), from: 2) == true)
        #expect(filter.accepts(frame(.ended), from: 2) == true)
        #expect(filter.accepts(frame(.began), from: 1) == true)
        #expect(filter.accepts([], from: 1) == true)
        #expect(filter.accepts(frame(.began), from: 2) == true)
    }

    @Test func onlyTrackpadShapesCount() {
        #expect(DeviceFilter.isTrackpad(width: 14267, height: 8509))
        #expect(DeviceFilter.isTrackpad(width: 15600, height: 11000))
        #expect(!DeviceFilter.isTrackpad(width: 5152, height: 9056))
        #expect(!DeviceFilter.isTrackpad(width: 30000, height: 1000))
        #expect(!DeviceFilter.isTrackpad(width: 0, height: 0))
    }
}
