import Foundation

/// Two quick, clean taps on one modifier key. Any other key or click in between cancels them.
public struct DoubleTap: Sendable {
    /// A longer press is a hold.
    public static let longestTap = 0.25
    public static let longestGap = 0.3

    private enum State {
        case idle
        /// Another key or button was used. Waits until every modifier is up.
        case spoiled
        case firstDown(TimeInterval)
        case firstUp(TimeInterval)
        case secondDown(TimeInterval)
    }

    private var state = State.idle

    public init() {}

    /// - Parameters:
    ///   - isDown: the chosen modifier is down.
    ///   - others: some other modifier is down.
    /// - Returns: true when the second tap just ended.
    public mutating func modifiersChanged(isDown: Bool, others: Bool, at time: TimeInterval) -> Bool {
        if others {
            state = .spoiled
            return false
        }
        switch (state, isDown) {
        case (.idle, true): state = .firstDown(time)
        case (.firstDown(let start), false):
            state = time - start <= Self.longestTap ? .firstUp(time) : .idle
        case (.firstUp(let end), true):
            state = time - end <= Self.longestGap ? .secondDown(time) : .firstDown(time)
        case (.secondDown(let start), false):
            state = .idle
            return time - start <= Self.longestTap
        case (.spoiled, false): state = .idle
        // The left and right key together, or a repeated report.
        case (.firstDown, true), (.secondDown, true): state = .spoiled
        case (.spoiled, true), (.idle, false), (.firstUp, false): break
        }
        return false
    }

    /// Another key was pressed or a button clicked.
    public mutating func interrupt() {
        switch state {
        case .firstDown, .secondDown, .spoiled: state = .spoiled
        case .idle, .firstUp: state = .idle
        }
    }
}
