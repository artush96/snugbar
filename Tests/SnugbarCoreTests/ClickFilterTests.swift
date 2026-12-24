import Testing

@testable import SnugbarCore

struct ClickFilterTests {
    @Test func swallowsAWholeClickMadeOnThePad() {
        var filter = ClickFilter()
        #expect(filter.shouldSwallow(.moved, isTracking: true) == true)
        #expect(filter.shouldSwallow(.down(button: 0), isTracking: true) == true)
        #expect(filter.shouldSwallow(.dragged(button: 0), isTracking: true) == true)
        #expect(filter.isWaitingForRelease)
        // The finger can lift, or the key can come up, before the button does.
        #expect(filter.shouldSwallow(.up(button: 0), isTracking: false) == true)
        #expect(!filter.isWaitingForRelease)
    }

    @Test func neverHidesTheReleaseOfAClickAnAppAlreadySaw() {
        var filter = ClickFilter()
        #expect(filter.shouldSwallow(.down(button: 0), isTracking: false) == false)
        #expect(filter.shouldSwallow(.dragged(button: 0), isTracking: true) == false)
        #expect(filter.shouldSwallow(.up(button: 0), isTracking: true) == false)
    }

    @Test func leavesAMouseAloneWhenNoFingerIsOnThePad() {
        var filter = ClickFilter()
        #expect(filter.shouldSwallow(.moved, isTracking: false) == false)
        #expect(filter.shouldSwallow(.down(button: 1), isTracking: false) == false)
    }

    @Test func buttonsAreIndependent() {
        var filter = ClickFilter()
        #expect(filter.shouldSwallow(.down(button: 0), isTracking: true) == true)
        #expect(filter.shouldSwallow(.up(button: 1), isTracking: true) == false)
        #expect(filter.isWaitingForRelease)
    }
}
