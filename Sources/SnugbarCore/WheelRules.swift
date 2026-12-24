/// How far one wheel event scrolls, in the three units macOS sends together.
public struct WheelAmount: Equatable, Sendable {
    public var lines: Int64
    public var points: Int64
    public var fixed: Double

    public init(lines: Int64, points: Int64, fixed: Double) {
        self.lines = lines
        self.points = points
        self.fixed = fixed
    }
}

public enum WheelRules {
    /// macOS counts ten points for a line.
    private static let pointsPerLine: Int64 = 10

    public static func change(
        _ amount: WheelAmount, isSideways: Bool, settings: MouseSettings
    ) -> WheelAmount {
        let reverses = isSideways ? settings.reversesSideways : settings.reverses
        var result = amount
        // A slow turn has less than one line, and then only the exact number has a direction.
        let direction = amount.fixed != 0 ? amount.fixed : Double(amount.points)
        if !isSideways, settings.lines != MouseSettings.asMac, direction != 0 {
            let lines = Int64(settings.lines) * (direction < 0 ? -1 : 1)
            result = WheelAmount(lines: lines, points: lines * pointsPerLine, fixed: Double(lines))
        }
        guard reverses else { return result }
        return WheelAmount(lines: -result.lines, points: -result.points, fixed: -result.fixed)
    }
}

/// Which presses of extra mouse buttons are ours. A press that is taken away takes its release along.
public struct MouseButtons: Equatable, Sendable {
    public enum Decision: Equatable, Sendable {
        case pass, swallow
        case run(MouseButtonUse)
    }

    private var taken: Set<Int> = []

    public init() {}

    public mutating func down(_ button: Int, use: MouseButtonUse) -> Decision {
        guard use != .asMac else { return .pass }
        taken.insert(button)
        return .run(use)
    }

    public func dragged(_ button: Int) -> Decision { taken.contains(button) ? .swallow : .pass }

    public mutating func up(_ button: Int) -> Decision { taken.remove(button) == nil ? .pass : .swallow }
}
