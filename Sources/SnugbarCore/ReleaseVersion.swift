import Foundation

/// The number of a release, such as 1.2.0. Its parts are compared as numbers, so 0.10 is newer than 0.9.
public struct ReleaseVersion: Comparable, Sendable, CustomStringConvertible {
    private static let longest = 4
    private let parts: [Int]

    /// - Parameter text: from outside, so only numbers and dots are accepted, with or without a "v" before them.
    public init?(_ text: String) {
        let number = text.hasPrefix("v") ? text.dropFirst() : text[...]
        let words = number.split(separator: ".", omittingEmptySubsequences: false)
        guard words.count <= Self.longest else { return nil }
        var parts: [Int] = []
        for word in words {
            guard (1...6).contains(word.count), word.utf8.allSatisfy({ (48...57).contains($0) }),
                let part = Int(word)
            else { return nil }
            parts.append(part)
        }
        self.parts = parts
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }

    /// 1.0 and 1.0.0 are the same.
    private var full: [Int] { parts + Array(repeating: 0, count: Self.longest - parts.count) }
    public static func == (one: Self, other: Self) -> Bool { one.full == other.full }
    public static func < (one: Self, other: Self) -> Bool { one.full.lexicographicallyPrecedes(other.full) }
}
