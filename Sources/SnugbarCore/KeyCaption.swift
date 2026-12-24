import Foundation

/// One key press, already as the text that people see.
public struct KeyPress: Equatable, Sendable {
    public enum Kind: Sendable {
        /// Typed text. Private by nature, so it is shown only when the user asks for every key.
        case typed
        /// A key without a character, such as Return or an arrow.
        case special
        case shortcut
        /// A button on the trackpad pad.
        case zone
    }

    public let text: String
    public let kind: Kind

    public init(_ text: String, _ kind: Kind) {
        self.text = text
        self.kind = kind
    }

    /// Option alone types characters such as @ on many keyboards, so with a character key it is no shortcut.
    public static func kind(
        hasCommand: Bool, hasControl: Bool, hasOption: Bool, isSpecial: Bool, isFunctionKey: Bool
    ) -> Kind {
        if hasCommand || hasControl || isFunctionKey { return .shortcut }
        if isSpecial { return hasOption ? .shortcut : .special }
        return .typed
    }
}

/// What appears on the screen or as one line in the file.
public struct KeyCaption: Identifiable, Equatable, Sendable {
    static let longest = 32
    /// Letters typed with less time between them belong together, in seconds.
    static let typingGap = 1.0

    public let id: Int
    public private(set) var text: String
    public private(set) var count = 1
    public let kind: KeyPress.Kind
    public let start: Date
    public private(set) var last: Date

    init(id: Int, _ press: KeyPress, at date: Date) {
        self.id = id
        text = press.text
        kind = press.kind
        start = date
        last = date
    }

    /// Letters are added, everything else is counted.
    /// - Returns: false when the press needs a caption of its own.
    mutating func join(_ press: KeyPress, at date: Date) -> Bool {
        guard press.kind == kind, date.timeIntervalSince(last) < Self.typingGap else { return false }
        if kind == .typed {
            guard text.count < Self.longest else { return false }
            text += press.text
        } else {
            guard press.text == text else { return false }
            count += 1
        }
        last = date
        return true
    }

    public var label: String { count > 1 ? "\(text) ×\(count)" : text }
}

/// The captions on the screen. They live only here, until their time is over.
public struct KeyStream: Equatable, Sendable {
    static let most = 5

    public private(set) var captions: [KeyCaption] = []
    private var nextID = 0

    public init() {}

    public mutating func add(_ press: KeyPress, at date: Date) {
        if let index = captions.indices.last, captions[index].join(press, at: date) { return }
        captions.append(KeyCaption(id: nextID, press, at: date))
        nextID += 1
        if captions.count > Self.most { captions.removeFirst() }
    }

    public mutating func expire(at date: Date, after seconds: TimeInterval) {
        captions.removeAll { date.timeIntervalSince($0.last) >= seconds }
    }

    public mutating func clear() { captions = [] }
}

/// Turns presses into lines of the file. A line is ready when nothing more can join it.
public struct KeyLines: Equatable, Sendable {
    private var open: KeyCaption?

    public init() {}

    /// - Returns: the caption that this press ended, if any.
    public mutating func add(_ press: KeyPress, at date: Date) -> KeyCaption? {
        if open?.join(press, at: date) == true { return nil }
        let ended = open
        open = KeyCaption(id: 0, press, at: date)
        return ended
    }

    /// - Parameter date: nil ends it in any case.
    public mutating func finish(at date: Date?) -> KeyCaption? {
        guard let ended = open else { return nil }
        if let date, date.timeIntervalSince(ended.last) < KeyCaption.typingGap { return nil }
        open = nil
        return ended
    }
}
