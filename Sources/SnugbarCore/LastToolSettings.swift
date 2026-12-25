import Foundation

public struct ArchiveSettings: Codable, Equatable, Sendable {
    public var isOn = false
    /// A double-click shows the contents instead of unpacking at once.
    public var looksFirst = false
    /// Nil unpacks beside the archive.
    public var folder: String?
    /// Also for a single file.
    public var alwaysMakesFolder = false
    public var showsResult = true
    public var trashesArchive = false
    /// The kinds that open with Snugbar.
    public var types: Set<ArchiveType> = []
    /// The app that opened each type before, by the type's identifier. It gets them back.
    public var ownersBefore: [String: String] = [:]

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? isOn
        looksFirst = (try? values.decode(Bool.self, forKey: .looksFirst)) ?? looksFirst
        folder = try? values.decode(String.self, forKey: .folder)
        alwaysMakesFolder = (try? values.decode(Bool.self, forKey: .alwaysMakesFolder)) ?? alwaysMakesFolder
        showsResult = (try? values.decode(Bool.self, forKey: .showsResult)) ?? showsResult
        trashesArchive = (try? values.decode(Bool.self, forKey: .trashesArchive)) ?? trashesArchive
        if let names = try? values.decode([String].self, forKey: .types) {
            types = Set(names.compactMap(ArchiveType.init))
        }
        ownersBefore = (try? values.decode([String: String].self, forKey: .ownersBefore)) ?? ownersBefore
    }
}

public struct RulesSettings: Codable, Equatable, Sendable {
    /// Minutes.
    public static let waits = [1, 5, 15, 60]
    public static let limits = [20, 50, 100, 500]
    /// Days.
    public static let ages = [7, 30, 90]

    public var isOn = false
    public var folders: [RuleFolder] = []
    public var isPaused = false
    /// A file is left alone until this long after its last change.
    public var wait = 1
    /// A rule that takes more files at once stops and asks.
    public var asksFrom = 100
    public var keepsDiaryFor = 30

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? isOn
        folders = (try? values.decode([ReadFolder].self, forKey: .folders))?.compactMap(\.folder) ?? folders
        isPaused = (try? values.decode(Bool.self, forKey: .isPaused)) ?? isPaused
        wait = values.one(of: Self.waits, .wait) ?? wait
        asksFrom = values.one(of: Self.limits, .asksFrom) ?? asksFrom
        keepsDiaryFor = values.one(of: Self.ages, .keepsDiaryFor) ?? keepsDiaryFor
    }

    /// A rule from a newer version that can't be understood is left out. The others stay.
    private struct ReadFolder: Decodable {
        struct Rule: Decodable {
            let rule: FileRule?
            init(from decoder: any Decoder) throws { rule = try? FileRule(from: decoder) }
        }
        enum Key: CodingKey { case path, rules }
        let folder: RuleFolder?

        init(from decoder: any Decoder) throws {
            guard let values = try? decoder.container(keyedBy: Key.self),
                let path = try? values.decode(String.self, forKey: .path)
            else {
                folder = nil
                return
            }
            let rules = (try? values.decode([Rule].self, forKey: .rules)) ?? []
            folder = RuleFolder(path: path, rules: rules.compactMap(\.rule))
        }
    }
}

public struct NotchSettings: Codable, Equatable, Sendable {
    /// Hours. 0 keeps them.
    public static let ages = [1, 8, 24, 168, 0]

    public var isOn = false
    /// False waits for a click.
    public var opensByResting = true
    /// In the order they are shown.
    public var cards: [NotchCard] = [.shelf, .copies, .timer, .controls]
    /// Charging would be there all day at a desk.
    public var signs = Set(NotchSign.allCases.filter { $0 != .charging })
    /// A small pill on screens without a notch.
    public var showsOnOthers = false
    public var hidesInFullScreen = true
    public var hidesInScreenshots = false
    public var emptiesShelfAfter = 24

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? isOn
        opensByResting = (try? values.decode(Bool.self, forKey: .opensByResting)) ?? opensByResting
        if let names = try? values.decode([String].self, forKey: .cards) {
            var seen: Set<NotchCard> = []
            cards = names.compactMap(NotchCard.init).filter { seen.insert($0).inserted }
        }
        if let names = try? values.decode([String].self, forKey: .signs) {
            signs = Set(names.compactMap(NotchSign.init))
        }
        showsOnOthers = (try? values.decode(Bool.self, forKey: .showsOnOthers)) ?? showsOnOthers
        hidesInFullScreen = (try? values.decode(Bool.self, forKey: .hidesInFullScreen)) ?? hidesInFullScreen
        hidesInScreenshots =
            (try? values.decode(Bool.self, forKey: .hidesInScreenshots)) ?? hidesInScreenshots
        emptiesShelfAfter = values.one(of: Self.ages, .emptiesShelfAfter) ?? emptiesShelfAfter
    }
}
