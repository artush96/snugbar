/// Lets one trackpad at a time control the pad when several are connected.
///
/// A trackpad takes over when a finger lands on it and lets go when its last finger lifts.
public struct DeviceFilter: Sendable {
    private var owner: UInt64?

    public init() {}

    /// - Returns: false when another trackpad is in use and this frame must be ignored.
    public mutating func accepts(_ frame: [Touch], from device: UInt64) -> Bool {
        if owner == nil, frame.contains(where: { $0.phase == .began }) { owner = device }
        guard let owner else { return true }
        guard owner == device else { return false }
        if !frame.contains(where: \.phase.isContact) { self.owner = nil }
        return true
    }

    /// Tells a trackpad from a Magic Mouse, which is taller than wide, and a Touch Bar, which is a thin strip.
    public static func isTrackpad(width: Int, height: Int) -> Bool {
        guard width > 0, height > 0 else { return false }
        return (1.1...2.5).contains(Double(width) / Double(height))
    }
}
