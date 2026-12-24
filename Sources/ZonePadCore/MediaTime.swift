/// Where a song or video is, in seconds, and how sliding moves it.
public struct MediaTime: Equatable, Sendable {
    /// One slide along a whole edge moves this far, or through the whole thing when it is shorter.
    public static let fullSlide = 600.0

    public let position: Double
    public let duration: Double

    /// Nil without a usable length, such as for a live stream.
    public init?(position: Double, duration: Double) {
        guard position.isFinite, duration.isFinite, duration > 0 else { return nil }
        self.position = min(max(position, 0), duration)
        self.duration = duration
    }

    public var share: Double { position / duration }

    public func moved(by steps: Int) -> MediaTime {
        let step = min(duration, Self.fullSlide) * EdgeSlider.media.step
        return MediaTime(position: position + Double(steps) * step, duration: duration) ?? self
    }
}
