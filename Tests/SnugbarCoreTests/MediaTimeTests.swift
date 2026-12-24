import SnugbarCore
import Testing

struct MediaTimeTests {
    @Test func aFullSlideMovesTenMinutesInSomethingLong() throws {
        let film = try #require(MediaTime(position: 1000, duration: 7200))
        #expect(abs(film.moved(by: 200).position - 1600) < 0.001)
        #expect(abs(film.moved(by: -100).position - 700) < 0.001)
    }

    @Test func aFullSlideCoversAShortSong() throws {
        let song = try #require(MediaTime(position: 0, duration: 200))
        #expect(abs(song.moved(by: 200).position - 200) < 0.001)
        #expect(abs(song.moved(by: 100).share - 0.5) < 0.001)
    }

    @Test func skippingMovesBySeconds() throws {
        let song = try #require(MediaTime(position: 7, duration: 200))
        #expect(song.moved(seconds: 10).position == 17)
        #expect(song.moved(seconds: -10).position == 0)
    }

    @Test func itNeverLeavesTheMedia() throws {
        let song = try #require(MediaTime(position: 190, duration: 200))
        #expect(song.moved(by: 500).position == 200)
        #expect(song.moved(by: -500).position == 0)
        #expect(MediaTime(position: 300, duration: 200)?.position == 200)
    }

    @Test func aLiveStreamHasNoTime() {
        #expect(MediaTime(position: 5, duration: 0) == nil)
        #expect(MediaTime(position: 5, duration: .infinity) == nil)
        #expect(MediaTime(position: .nan, duration: 10) == nil)
    }
}
