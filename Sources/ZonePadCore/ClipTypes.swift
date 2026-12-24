import Foundation

/// What a copy is, for its icon, the filters and what can be done with it.
public enum ClipType: String, Sendable {
    case text, link, email, color, image, video, file
}

/// The choices above the list.
public enum HistoryFilter: CaseIterable, Sendable {
    case all, pinned, text, links, images, videos, files

    /// Nil shows every type.
    public var types: [ClipType]? {
        switch self {
        case .all, .pinned: nil
        case .text: [.text, .color]
        case .links: [.link, .email]
        case .images: [.image]
        case .videos: [.video]
        case .files: [.file]
        }
    }

    /// The filter `step` places further, starting again at the end.
    public func moved(by step: Int) -> HistoryFilter {
        let all = Self.allCases
        let index = (all.firstIndex(of: self) ?? 0) + step
        return all[(index % all.count + all.count) % all.count]
    }
}

public struct ClipColor: Equatable, Sendable {
    /// From 0 to 1.
    public let red, green, blue, alpha: Double
}

extension ClipRules {
    /// Longer text is never one link or colour.
    private static let longestLink = 2000

    public static func type(of text: String) -> ClipType {
        guard text.utf8.count <= longestLink else { return .text }
        if color(in: text) != nil { return .color }
        guard let link = link(in: text) else { return .text }
        return link.scheme == "mailto" ? .email : .link
    }

    /// The web or email address, when the text is nothing else.
    public static func link(in text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.count <= longestLink, !text.contains(where: \.isWhitespace) else {
            return nil
        }
        let small = text.lowercased()
        if small.hasPrefix("http://") || small.hasPrefix("https://") || small.hasPrefix("www.") {
            return WebLink.parse(text)
        }
        guard text.wholeMatch(of: /[^@:\/?&]+@[^@:\/?&]+\.[^@:\/?&.]{2,}/) != nil else { return nil }
        var mail = URLComponents()
        mail.scheme = "mailto"
        mail.path = text
        return mail.url
    }

    /// Colours as designers and web pages write them: `#A1B2C3`, `#abc`, `rgb(1, 2, 3)` or `rgba(1, 2, 3, 0.5)`.
    public static func color(in text: String) -> ClipColor? {
        guard text.utf8.count <= 60 else { return nil }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.hasPrefix("#") { return hexColor(String(text.dropFirst())) }
        guard let match = text.wholeMatch(of: /rgba?\(([^()]*)\)/) else { return nil }
        let parts = match.1.split(whereSeparator: { ", /".contains($0) }).map { Double($0) }
        let numbers = parts.compactMap { $0 }
        guard numbers.count == parts.count, (3...4).contains(numbers.count),
            numbers.prefix(3).allSatisfy({ (0...255).contains($0) })
        else { return nil }
        let alpha = numbers.count == 4 ? numbers[3] : 1
        guard (0...1).contains(alpha) else { return nil }
        return ClipColor(
            red: numbers[0] / 255, green: numbers[1] / 255, blue: numbers[2] / 255, alpha: alpha)
    }

    private static func hexColor(_ digits: String) -> ClipColor? {
        guard digits.allSatisfy(\.isHexDigit) else { return nil }
        // "#123" is more often a number, such as an issue, than a colour.
        if digits.count == 3, digits.allSatisfy(\.isNumber) { return nil }
        let full = digits.count == 3 ? digits.map { "\($0)\($0)" }.joined() : digits
        guard full.count == 6 || full.count == 8, let value = UInt32(full, radix: 16) else { return nil }
        let bytes = full.count == 6 ? value << 8 | 0xFF : value
        func part(_ shift: UInt32) -> Double { Double(bytes >> shift & 0xFF) / 255 }
        return ClipColor(red: part(24), green: part(16), blue: part(8), alpha: part(0))
    }
}

extension Shortcut {
    /// Whether every app can lose this key press without the user noticing: a letter alone is needed for typing.
    public var isSafeEverywhere: Bool {
        !modifiers.isDisjoint(with: [.command, .option, .control])
    }
}
