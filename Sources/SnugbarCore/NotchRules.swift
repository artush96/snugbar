import CoreGraphics
import Foundation

public enum NotchCard: String, Codable, CaseIterable, Sendable {
    case shelf, copies, timer, controls, stats, meeting
}

/// What shows beside the closed notch, while it is true.
public enum NotchSign: String, Codable, CaseIterable, Sendable {
    case timer, muted, awake, recording, charging
}

/// Where the notch and what belongs to it lie. Coordinates grow upwards, as on a Mac screen.
public struct NotchPlace: Equatable, Sendable {
    /// The dead space itself, or a small pill on a screen without one.
    public let closed: CGRect
    public let hasNotch: Bool
    /// The height of the menu bar.
    private let bar: CGFloat
    private let screen: CGRect

    /// - Parameters:
    ///   - left: the usable part of the menu bar left of the notch. Nil without a notch.
    ///   - pill: the size where there is no notch. Nil shows nothing there.
    public init?(screen: CGRect, bar: CGFloat, left: CGRect?, right: CGRect?, pill: CGSize?) {
        self.screen = screen
        self.bar = bar
        if let left, let right, right.minX > left.maxX, bar > 0 {
            hasNotch = true
            closed = CGRect(
                x: left.maxX, y: screen.maxY - bar, width: right.minX - left.maxX, height: bar)
        } else if let pill {
            hasNotch = false
            closed = CGRect(
                x: screen.midX - pill.width / 2, y: screen.maxY - pill.height, width: pill.width,
                height: pill.height)
        } else {
            return nil
        }
    }

    /// Below the menu bar, so it never covers an icon.
    public func opened(_ size: CGSize) -> CGRect {
        let width = min(size.width, screen.width)
        let x = min(max(closed.midX - width / 2, screen.minX), screen.maxX - width)
        return CGRect(x: x, y: screen.maxY - bar - size.height, width: width, height: size.height)
    }

    /// Directly left of the notch.
    public func signs(width: CGFloat) -> CGRect {
        CGRect(x: closed.minX - width, y: closed.minY, width: width, height: closed.height)
    }
}

/// A countdown. The time is not counted but worked out, so sleep doesn't matter.
public struct Countdown: Codable, Equatable, Sendable {
    /// Minutes.
    public static let lengths = [5, 10, 25, 60]
    public private(set) var end: Date?
    /// What was left when it was paused.
    public private(set) var rest: TimeInterval?

    public init() {}

    public var isRunning: Bool { end != nil }
    public var isPaused: Bool { rest != nil }

    public mutating func start(minutes: Int, at now: Date) {
        rest = nil
        end = now.addingTimeInterval(Double(minutes) * 60)
    }

    public mutating func pause(at now: Date) {
        guard let end else { return }
        rest = max(end.timeIntervalSince(now), 0)
        self.end = nil
    }

    public mutating func resume(at now: Date) {
        guard let rest else { return }
        end = now.addingTimeInterval(rest)
        self.rest = nil
    }

    public mutating func cancel() {
        end = nil
        rest = nil
    }

    public func left(at now: Date) -> TimeInterval? { rest ?? end.map { max($0.timeIntervalSince(now), 0) } }
}

public struct ShelfItem: Codable, Equatable, Identifiable, Sendable {
    public let path: String
    public let added: Date
    public var id: String { path }

    public init(path: String, added: Date) {
        self.path = path
        self.added = added
    }
}

/// Links to files that wait for a moment. The files themselves stay where they are.
public struct Shelf: Codable, Equatable, Sendable {
    public static let most = 30
    /// Newest first.
    public private(set) var items: [ShelfItem] = []

    public init() {}

    public mutating func add(_ paths: [String], at now: Date) {
        let new = paths.filter { !$0.isEmpty }.map { ShelfItem(path: $0, added: now) }
        items.removeAll { item in new.contains { $0.path == item.path } }
        items = Array((new + items).prefix(Self.most))
    }

    public mutating func remove(_ path: String) { items.removeAll { $0.path == path } }
    public mutating func clear() { items = [] }

    /// - Parameter hours: 0 keeps everything.
    public mutating func forget(after hours: Int, now: Date) {
        guard hours > 0 else { return }
        items.removeAll { now.timeIntervalSince($0.added) >= Double(hours) * 3600 }
    }

    /// When the next one is too old.
    public func due(after hours: Int) -> Date? {
        guard hours > 0 else { return nil }
        return items.map(\.added).min()?.addingTimeInterval(Double(hours) * 3600)
    }
}

/// The address to join a meeting, somewhere in its invitation.
public enum MeetingLink {
    private static let hosts = [
        "zoom.us", "zoomgov.com", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com",
        "whereby.com", "meet.jit.si", "facetime.apple.com",
    ]

    public static func find(in texts: [String?]) -> URL? {
        for text in texts.compactMap(\.self) {
            for word in text.split(whereSeparator: { $0.isWhitespace || "<>\"'()".contains($0) }) {
                guard word.lowercased().hasPrefix("https://"),
                    let url = URL(string: word.trimmingCharacters(in: CharacterSet(charactersIn: ".,;"))),
                    let host = url.host()?.lowercased(),
                    hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) })
                else { continue }
                return url
            }
        }
        return nil
    }
}
