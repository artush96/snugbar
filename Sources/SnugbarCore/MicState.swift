/// Whether the microphones should be silent.
public struct MicState: Equatable, Sendable {
    private var chosen = false
    private var isHeld = false

    public init() {}

    public var isMuted: Bool { chosen != isHeld }

    public mutating func toggle() { chosen.toggle() }
    public mutating func hold() { isHeld = true }
    public mutating func release() { isHeld = false }

    /// Another app or System Settings changed it. That counts from now on, also when a held key is let go.
    public mutating func adopt(_ isMuted: Bool) {
        chosen = isMuted
        isHeld = false
    }
}
