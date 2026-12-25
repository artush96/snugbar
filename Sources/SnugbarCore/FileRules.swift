import Foundation

public enum FileKind: String, Codable, CaseIterable, Sendable {
    case folder, image, video, audio, document, archive, installer, app, other
}

/// What a rule can ask about a file.
public struct FileFacts: Equatable, Sendable {
    public var name: String
    public var kind: FileKind
    /// Bytes. Nil when it wasn't counted.
    public var size: Int64?
    public var added: Date?
    public var changed: Date?
    public var opened: Date?
    /// Addresses it was downloaded from.
    public var sources: [String]
    public var tags: [String]
    /// Only read when a rule asks for it.
    public var words: String?

    public init(
        name: String, kind: FileKind, size: Int64? = nil, added: Date? = nil, changed: Date? = nil,
        opened: Date? = nil, sources: [String] = [], tags: [String] = [], words: String? = nil
    ) {
        self.name = name
        self.kind = kind
        self.size = size
        self.added = added
        self.changed = changed
        self.opened = opened
        self.sources = sources
        self.tags = tags
        self.words = words
    }
}

public struct RuleCondition: Codable, Equatable, Identifiable, Sendable {
    public enum Subject: String, Codable, CaseIterable, Sendable {
        case name, ending, kind, largerThan, smallerThan, added, changed, opened, source, tag, words
    }

    public var id = UUID()
    public var subject: Subject
    /// For names, endings, addresses, tags and words.
    public var text = ""
    /// Megabytes or days.
    public var number = 30
    public var kind = FileKind.image

    public init(_ subject: Subject, text: String = "", number: Int = 30, kind: FileKind = .image) {
        self.subject = subject
        self.text = text
        self.number = number
        self.kind = kind
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // An unknown subject makes the whole rule unreadable. Leaving it out would let the rule take more files.
        subject = try values.decode(Subject.self, forKey: .subject)
        id = (try? values.decode(UUID.self, forKey: .id)) ?? id
        text = (try? values.decode(String.self, forKey: .text)) ?? text
        number = (try? values.decode(Int.self, forKey: .number)) ?? number
        kind = try values.decodeIfPresent(FileKind.self, forKey: .kind) ?? kind
    }

    public var usesText: Bool { [.name, .ending, .source, .tag, .words].contains(subject) }
    public var usesDays: Bool { [.added, .changed, .opened].contains(subject) }
    public var usesSize: Bool { [.largerThan, .smallerThan].contains(subject) }

    var isComplete: Bool {
        usesText ? !parts.isEmpty : usesDays || usesSize ? (1...100_000).contains(number) : true
    }

    /// Several words with commas between them mean any of them.
    private var parts: [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private func date(in facts: FileFacts) -> Date? {
        switch subject {
        case .added: facts.added
        case .changed: facts.changed
        case .opened: facts.opened
        default: nil
        }
    }

    /// When this becomes true by waiting.
    func due(_ facts: FileFacts) -> Date? {
        date(in: facts)?.addingTimeInterval(Double(number) * 86_400)
    }

    /// False for everything that isn't known.
    func matches(_ facts: FileFacts, now: Date) -> Bool {
        guard isComplete else { return false }
        func contains(_ text: String) -> Bool { parts.contains { text.localizedStandardContains($0) } }
        switch subject {
        case .name: return contains((facts.name as NSString).deletingPathExtension)
        case .ending:
            let name = facts.name.lowercased()
            return parts.contains { part in
                name.hasSuffix("." + part.lowercased().drop { $0 == "." || $0 == "*" })
            }
        case .kind: return facts.kind == kind
        case .largerThan: return facts.size.map { $0 > Int64(number) * 1_000_000 } ?? false
        case .smallerThan: return facts.size.map { $0 < Int64(number) * 1_000_000 } ?? false
        case .added, .changed, .opened: return due(facts).map { $0 <= now } ?? false
        case .source: return facts.sources.contains(where: contains)
        case .tag:
            return facts.tags.contains { tag in
                parts.contains { $0.localizedCaseInsensitiveCompare(tag) == .orderedSame }
            }
        case .words: return facts.words.map(contains) ?? false
        }
    }
}

public struct RuleAction: Codable, Equatable, Identifiable, Sendable {
    public enum Verb: String, Codable, CaseIterable, Sendable {
        case move, copy, sortByMonth, sortByKind, rename, tag, unpack, trash, shortcut, tell
    }

    public var id = UUID()
    public var verb: Verb
    /// A folder, a pattern for the name, a tag, or the ID of an Apple Shortcut.
    public var value = ""
    /// Of the Apple Shortcut.
    public var title = ""

    public init(_ verb: Verb, _ value: String = "", title: String = "") {
        self.verb = verb
        self.value = value
        self.title = title
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        verb = try values.decode(Verb.self, forKey: .verb)
        id = (try? values.decode(UUID.self, forKey: .id)) ?? id
        value = (try? values.decode(String.self, forKey: .value)) ?? value
        title = (try? values.decode(String.self, forKey: .title)) ?? title
    }

    public var needsFolder: Bool { verb == .move || verb == .copy }
    /// The file is somewhere else afterwards, so nothing can follow.
    var isLast: Bool { verb == .trash }
    var isComplete: Bool {
        switch verb {
        case .move, .copy, .tag, .shortcut: !value.isEmpty
        case .rename: value.contains(NamePattern.name)
        case .sortByMonth, .sortByKind, .unpack, .trash, .tell: true
        }
    }
}

public struct FileRule: Codable, Equatable, Identifiable, Sendable {
    public static let most = 10

    public var id = UUID()
    public var name: String
    /// Off until the user has seen which files it takes.
    public var isOn = false
    /// False: one is enough.
    public var needsAll = true
    public var conditions: [RuleCondition]
    public var actions: [RuleAction]

    public init(name: String, conditions: [RuleCondition] = [], actions: [RuleAction] = []) {
        self.name = name
        self.conditions = conditions
        self.actions = actions
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        id = (try? values.decode(UUID.self, forKey: .id)) ?? id
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? isOn
        needsAll = (try? values.decode(Bool.self, forKey: .needsAll)) ?? needsAll
        conditions = try values.decode([RuleCondition].self, forKey: .conditions)
        actions = try values.decode([RuleAction].self, forKey: .actions)
    }

    public var isComplete: Bool {
        // A rule without conditions would take every file.
        !conditions.isEmpty && conditions.count <= Self.most && conditions.allSatisfy(\.isComplete)
            && !actions.isEmpty && actions.count <= Self.most && actions.allSatisfy(\.isComplete)
            && !actions.dropLast().contains(where: \.isLast)
    }

    public var needsSize: Bool { conditions.contains(where: \.usesSize) }
    public var needsWords: Bool { conditions.contains { $0.subject == .words } }

    public func matches(_ facts: FileFacts, now: Date) -> Bool {
        guard isComplete else { return false }
        return needsAll
            ? conditions.allSatisfy { $0.matches(facts, now: now) }
            : conditions.contains { $0.matches(facts, now: now) }
    }

    /// The next moment when waiting alone could make it fit. Nil when it never will, or does already.
    public func due(_ facts: FileFacts, now: Date) -> Date? {
        guard isComplete else { return nil }
        let days = conditions.filter(\.usesDays)
        let dates = days.compactMap { $0.due(facts) }
        guard needsAll else { return dates.filter { $0 > now }.min() }
        let others = conditions.filter { !$0.usesDays }
        guard dates.count == days.count, others.allSatisfy({ $0.matches(facts, now: now) }) else {
            return nil
        }
        return dates.max().flatMap { $0 > now ? $0 : nil }
    }
}

public struct RuleFolder: Codable, Equatable, Identifiable, Sendable {
    public var path: String
    public var rules: [FileRule]
    public var id: String { path }

    public init(path: String, rules: [FileRule] = []) {
        self.path = path
        self.rules = rules
    }
}

/// New names from old ones.
public enum NamePattern {
    public static let name = "{name}"
    public static let date = "{date}"

    /// The ending always stays.
    public static func apply(_ pattern: String, to file: String, date: Date) -> String {
        let ending = (file as NSString).pathExtension
        let plain = ending.isEmpty ? file : (file as NSString).deletingPathExtension
        var result =
            pattern
            // First, so that a file called "{name}" doesn't matter.
            .replacingOccurrences(of: Self.date, with: day(date))
            .replacingOccurrences(of: Self.name, with: plain)
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // It would be hidden otherwise.
        while result.hasPrefix(".") { result.removeFirst() }
        guard !result.isEmpty else { return file }
        // macOS allows 255 bytes for a name.
        while result.utf8.count + ending.utf8.count > 240 { result.removeLast() }
        return ending.isEmpty ? result : "\(result).\(ending)"
    }

    public static func day(_ date: Date) -> String { String(month(date) + format("-%02d", .day, date)) }
    public static func month(_ date: Date) -> String {
        format("%04d", .year, date) + format("-%02d", .month, date)
    }

    private static func format(_ pattern: String, _ part: Calendar.Component, _ date: Date) -> String {
        String(format: pattern, Calendar(identifier: .gregorian).component(part, from: date))
    }
}

/// Which folders may have rules, and which may receive files.
public struct RulePlaces: Sendable {
    private let home: String

    /// - Parameter home: without links.
    public init(home: String) { self.home = home.lowercased() }

    public func canWatch(_ path: String) -> Bool {
        let path = path.lowercased()
        if path.hasPrefix("/volumes/") { return isVisible(path, after: "/volumes/", depth: 2) }
        return isVisible(path, after: home + "/", depth: 1) && !SafePaths.isInside(path, home + "/library")
    }

    public func canReceive(_ path: String) -> Bool {
        let cloud = home + "/library/mobile documents/com~apple~clouddocs"
        return canWatch(path) || SafePaths.isInside(path, cloud)
    }

    private func isVisible(_ path: String, after start: String, depth: Int) -> Bool {
        guard path.hasPrefix(start) else { return false }
        let parts = path.dropFirst(start.count).split(separator: "/", omittingEmptySubsequences: false)
        return parts.count >= depth
            && !parts.contains { $0.isEmpty || $0.hasPrefix(".") || $0.hasSuffix(".app") }
    }

    public enum Problem: Equatable, Sendable { case notComplete, folderNotAllowed, sameFolder, loop }

    /// Why this rule can't work, with the other rules around it.
    public func problem(of rule: FileRule, in folder: String, all: [RuleFolder]) -> Problem? {
        guard rule.isComplete else { return .notComplete }
        let targets = rule.actions.filter(\.needsFolder).map(\.value)
        guard targets.allSatisfy(canReceive) else { return .folderNotAllowed }
        if targets.contains(where: { $0.lowercased() == folder.lowercased() }) { return .sameFolder }
        // Follows files from folder to folder. Coming back here means they would never rest.
        var seen: Set<String> = []
        var open = targets.map { $0.lowercased() }
        while let next = open.popLast() {
            if next == folder.lowercased() { return .loop }
            guard seen.insert(next).inserted else { continue }
            open += all.filter { $0.path.lowercased() == next }.flatMap(\.rules)
                .filter { $0.isOn && $0.id != rule.id }
                .flatMap(\.actions).filter(\.needsFolder).map { $0.value.lowercased() }
        }
        return nil
    }
}

public enum UnfinishedFile {
    private static let endings: Set = [
        "download", "crdownload", "part", "partial", "tmp", "temp", "opdownload", "aria2", "filepart",
    ]

    /// A download or copy still being written, by its name.
    public static func isOne(_ name: String) -> Bool {
        name.hasPrefix(".") || name.hasPrefix("~$")
            || endings.contains((name as NSString).pathExtension.lowercased())
    }
}
