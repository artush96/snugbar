import AppKit
import Observation
import SnugbarCore

/// One file and what a rule did to it.
struct DiaryEntry: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    /// The same for all files that were done in one go.
    let run: UUID
    let date: Date
    let rule: String
    let folder: String
    let file: String
    var steps: [RuleStep]
    let failure: RuleFailure?
    var isUndone = false

    var canUndo: Bool { !isUndone && steps.contains(where: \.canUndo) }
}

/// Does what the user's rules say with files that arrive in a folder. macOS wakes it. It never looks by itself, except at
/// the moment a file becomes old enough for a rule.
@MainActor
@Observable
final class FolderRules: Tool {
    /// A rule that would take more files than the user wants at once.
    struct Held: Equatable, Sendable { let rule: String, count: Int }

    private struct Saved: Codable {
        var diary: [DiaryEntry] = []
        /// Which rule was already done with which file.
        var done: Set<String> = []
    }

    /// What was found in the folders, away from the main thread.
    private struct Found: Sendable {
        var matches: [(folder: String, rule: UUID, path: String, key: String)] = []
        var due: Date?
        var identities: Set<String> = []
        var words: [String: String] = [:]

        mutating func wake(_ date: Date?) {
            guard let date else { return }
            due = min(due ?? date, date)
        }
    }

    /// Everything that `look` needs.
    private struct Job: Sendable {
        let folders: [RuleFolder]
        let done: Set<String>
        let words: [String: String]
        let wait: TimeInterval
        let now: Date
    }

    private static let mostEntries = 1000
    private static let shortestPause: TimeInterval = 10

    private(set) var diary: [DiaryEntry] = []
    private(set) var held: [UUID: Held] = [:]
    private(set) var isChecking = false
    /// Folders that macOS doesn't let us read.
    private(set) var refused: Set<String> = []
    private(set) var isUndoing = false
    /// An undo that didn't work completely.
    private(set) var stayed = 0
    var isWatching: Bool { !watched.isEmpty }

    @ObservationIgnored let settings: ConfigStore
    @ObservationIgnored let home: String
    @ObservationIgnored private let files: RuleFiles
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let ask: ((Held) -> Void)?
    @ObservationIgnored private let openWindow: () -> Void
    @ObservationIgnored private let watcher = FolderWatcher()
    @ObservationIgnored private let panel = OfferPanel()
    @ObservationIgnored private let program: ArchiveProgram
    @ObservationIgnored private var watched: Set<String> = []
    @ObservationIgnored private var known: [UUID: FileRule] = [:]
    @ObservationIgnored private var done: Set<String> = []
    /// Words in files, so that no picture is read twice.
    @ObservationIgnored private var words: [String: String] = [:]
    /// How many files the user saw when turning a rule on.
    @ObservationIgnored private var approved: [UUID: Int] = [:]
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastCheck = Date.distantPast
    @ObservationIgnored private var isStopped = false
    @ObservationIgnored private var hasMore = false
    @ObservationIgnored var isSuspended = false

    /// - Parameters:
    ///   - now: the time. Tests move it.
    ///   - ask: takes the question about too many files. Tests use it.
    init(
        settings: ConfigStore, home: String = Files.home,
        folder: URL = ConfigStore.defaultFile.deletingLastPathComponent().appending(path: "Rules"),
        trash: @escaping RemovedFiles.Trash = RemovedFiles.moveToTrash,
        program: ArchiveProgram = ArchiveProgram(), now: @escaping () -> Date = { .now },
        tell: (@MainActor (String, String) -> Void)? = nil,
        runShortcut: @escaping @MainActor (String, String) async -> Bool = {
            (try? await ShortcutsCatalog.run($0, file: $1)) != nil
        },
        ask: ((Held) -> Void)? = nil, openWindow: @escaping () -> Void = {}
    ) {
        self.settings = settings
        self.home = home
        self.folder = folder
        self.program = program
        self.now = now
        self.ask = ask
        self.openWindow = openWindow
        files = RuleFiles(
            home: home,
            removed: RemovedFiles(
                file: folder.appending(path: "removed.json"), most: Self.mostEntries, home: home, trash: trash
            ),
            program: program,
            tell: tell ?? { [panel] rule, file in
                panel.show(
                    rule, note: file, symbol: "folder.badge.gearshape", button: Strings.look, openWindow)
            }, runShortcut: runShortcut)
        if let data = try? Data(contentsOf: file),
            let saved = try? JSONDecoder().decode(Saved.self, from: data)
        {
            diary = saved.diary
            done = saved.done
        }
    }

    private var file: URL { folder.appending(path: "diary.json") }
    private var options: RulesSettings { settings.settings.rules }
    var places: RulePlaces { RulePlaces(home: home) }

    func run(_ action: ToolAction) throws(ActionFailure) {}

    func settingsChanged() {
        let rules = options.folders.flatMap(\.rules)
        for rule in rules {
            var before = known[rule.id]
            before?.isOn = rule.isOn
            before?.name = rule.name
            // A changed rule looks at every file again.
            if let before, before != rule { done = done.filter { !$0.hasPrefix(rule.id.uuidString) } }
        }
        known = Dictionary(rules.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        for id in held.keys where known[id]?.isOn != true { held[id] = nil }
        let active = options.isPaused ? [] : Set(self.active.map(\.path))
        if active != watched {
            watched = active
            watcher.stop()
            if !active.isEmpty {
                watcher.start(active.sorted().map { URL(filePath: $0) }) { [weak self] in self?.checkSoon() }
            }
        }
        checkSoon()
    }

    func stop() {
        isStopped = true
        watcher.stop()
        timer?.invalidate()
        timer = nil
        panel.close()
        program.stop()
    }

    /// The diary holds names of files. The rules stay in the settings.
    func forget() {
        files.removed.forget()
        try? FileManager.default.removeItem(at: folder)
    }

    /// Folders with rules that can run.
    private var active: [RuleFolder] {
        options.folders.compactMap { folder in
            guard places.canWatch(folder.path) else { return nil }
            var folder = folder
            folder.rules = folder.rules.filter {
                $0.isOn && places.problem(of: $0, in: folder.path, all: options.folders) == nil
            }
            return folder.rules.isEmpty ? nil : folder
        }
    }

    // MARK: Waiting

    private func checkSoon() {
        guard !watched.isEmpty else {
            timer?.invalidate()
            timer = nil
            return
        }
        // A download changes its folder all the time.
        let earliest = lastCheck.addingTimeInterval(Self.shortestPause)
        if earliest <= now() { Task { await check() } } else { wake(at: earliest) }
    }

    private func wake(at date: Date) {
        guard !isStopped, timer.map({ !$0.isValid || $0.fireDate > date }) ?? true else { return }
        timer?.invalidate()
        let timer = Timer(timeInterval: max(date.timeIntervalSince(now()), 1), repeats: false) {
            [weak self] _ in
            MainActor.assumeIsolated {
                self?.timer = nil
                Task { await self?.check() }
            }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: Looking

    /// Looks at all folders now and does what the rules say.
    func check() async {
        guard !isStopped, !options.isPaused else { return }
        guard !isChecking, !isUndoing else {
            hasMore = true
            return
        }
        isChecking = true
        repeat {
            hasMore = false
            await checkOnce()
        } while hasMore && !isStopped
        isChecking = false
    }

    private func checkOnce() async {
        let active = active
        lastCheck = now()
        refused = await Task.detached {
            Set(active.map(\.path).filter { !Self.canRead($0) })
        }.value
        let job = Job(
            folders: active, done: done, words: words, wait: Double(options.wait) * 60, now: now())
        let found = await Task.detached(priority: .utility) { Self.look(job) }.value
        guard !isStopped, !options.isPaused else { return }
        words = found.words
        // A folder on a disk that isn't connected now must not be forgotten.
        if refused.isEmpty {
            done = done.filter { key in found.identities.contains(String(key.dropFirst(36 + 1))) }
        }
        let counts = Dictionary(grouping: found.matches, by: \.rule).mapValues(\.count)
        for (id, count) in counts {
            guard let rule = known[id], count > max(options.asksFrom, approved[id] ?? 0) else {
                held[id] = nil
                continue
            }
            let question = Held(rule: rule.name, count: count)
            if held[id] == nil { say(question) }
            held[id] = question
        }
        for id in held.keys where counts[id] == nil { held[id] = nil }
        let run = UUID()
        var here = Dictionary(found.matches.map { ($0.path, $0.path) }, uniquingKeysWith: { $1 })
        for match in found.matches where held[match.rule] == nil {
            guard !isStopped, !options.isPaused else { break }
            // Turned off, or changed, while the others were being done.
            guard let rule = known[match.rule], rule.isOn, let path = here[match.path],
                (path as NSString).deletingLastPathComponent == match.folder
            else { continue }
            here[match.path] = await use(rule, on: path, folder: match.folder, key: match.key, run: run)
        }
        for id in counts.keys where held[id] == nil { approved[id] = nil }
        if !found.matches.isEmpty { save() }
        if let due = found.due { wake(at: due) }
    }

    /// - Returns: where the file is now, or nil when it is gone from there.
    private func use(
        _ rule: FileRule, on start: String, folder: String, key: String, run: UUID
    ) async -> String? {
        var path: String? = start
        var steps: [RuleStep] = []
        var failure: RuleFailure?
        for action in rule.actions {
            guard let current = path else { break }
            let facts = await Task.detached { RuleFiles.facts(current, withSize: true) }.value
            guard let facts else {
                failure = .gone
                break
            }
            // The first time it is looked at again: an earlier rule may have changed it.
            if steps.isEmpty, action.id == rule.actions.first?.id, !rule.needsWords,
                !rule.matches(facts, now: now())
            {
                return path
            }
            switch await files.run(action, on: current, facts: facts, rule: rule.name) {
            case .success(let result):
                steps += result.steps
                path = result.path
            case .failure(let reason): failure = reason
            }
            if failure != nil { break }
        }
        done.insert(key)
        diary.insert(
            DiaryEntry(
                id: UUID(), run: run, date: now(), rule: rule.name, folder: folder,
                file: (start as NSString).lastPathComponent, steps: steps, failure: failure), at: 0)
        // After each file, so it can be undone even if Snugbar is stopped in between.
        save()
        return path
    }

    nonisolated private static func canRead(_ path: String) -> Bool {
        guard let folder = opendir(path) else { return false }
        closedir(folder)
        return true
    }

    nonisolated private static func look(_ job: Job) -> Found {
        var found = Found()
        for folder in job.folders {
            for name in Files.names(in: folder.path).sorted() where !UnfinishedFile.isOne(name) {
                let path = folder.path + "/" + name
                guard let mark = FileMark(path) else { continue }
                found.identities.insert(mark.identity)
                let rules = folder.rules.filter { !job.done.contains(key($0, mark)) }
                guard !rules.isEmpty,
                    var facts = RuleFiles.facts(path, withSize: rules.contains(where: \.needsSize))
                else { continue }
                var settled: Date?
                for rule in rules {
                    if rule.needsWords, facts.words == nil {
                        let place = "\(mark.identity)/\(facts.changed?.timeIntervalSince1970 ?? 0)"
                        let words = job.words[place] ?? RuleFiles.words(in: path, kind: facts.kind)
                        found.words[place] = words
                        facts.words = words
                    }
                    guard rule.matches(facts, now: job.now) else {
                        found.wake(rule.due(facts, now: job.now))
                        continue
                    }
                    if settled == nil {
                        settled = (RuleFiles.lastChange(path) ?? job.now).addingTimeInterval(job.wait)
                    }
                    if let settled, settled > job.now {
                        found.wake(settled)
                    } else {
                        found.matches.append((folder.path, rule.id, path, key(rule, mark)))
                    }
                }
            }
        }
        return found
    }

    nonisolated private static func key(_ rule: FileRule, _ mark: FileMark) -> String {
        rule.id.uuidString + "/" + mark.identity
    }

    // MARK: For the editor

    /// The files that a rule would take now, without waiting.
    func preview(_ rule: FileRule, in folder: String) async -> [String] {
        let job = Job(
            folders: [RuleFolder(path: folder, rules: [rule])], done: [], words: words, wait: -86_400 * 365,
            now: now())
        let found = await Task.detached(priority: .userInitiated) { Self.look(job) }.value
        words.merge(found.words) { $1 }
        return found.matches.map { ($0.path as NSString).lastPathComponent }
    }

    /// Call after the user saw which files it takes.
    func turnOn(_ id: UUID, seen count: Int) {
        approved[id] = count
        edit(id) { $0.isOn = true }
    }

    func edit(_ id: UUID, _ change: (inout FileRule) -> Void) {
        settings.edit { settings in
            for folder in settings.settings.rules.folders.indices {
                guard
                    let rule = settings.settings.rules.folders[folder].rules.firstIndex(where: { $0.id == id }
                    )
                else { continue }
                change(&settings.settings.rules.folders[folder].rules[rule])
            }
        }
    }

    // MARK: Too many files

    private func say(_ question: Held) {
        if let ask { return ask(question) }
        panel.show(
            Strings.ruleHeld(question), note: Strings.ruleHeldNote, symbol: "hand.raised",
            button: Strings.look, openWindow)
    }

    func allowHeld(_ id: UUID) async {
        guard let question = held.removeValue(forKey: id) else { return }
        approved[id] = question.count
        await check()
    }

    // MARK: Undoing

    func undo(_ ids: Set<UUID>) async {
        guard !isUndoing, !isChecking else { return }
        isUndoing = true
        stayed = 0
        // The newest first: one rule can have used the result of another.
        for id in diary.filter({ ids.contains($0.id) && $0.canUndo }).map(\.id) {
            guard let entry = diary.first(where: { $0.id == id }) else { continue }
            var left = entry.steps
            while let step = left.last, await files.undo(step) { left.removeLast() }
            guard let index = diary.firstIndex(where: { $0.id == id }) else { continue }
            diary[index].steps = left
            diary[index].isUndone = left.isEmpty
            if !left.isEmpty { stayed += 1 }
            // The file is back in the folder. The rules must not take it again.
            if let identity = FileMark(entry.folder + "/" + entry.file)?.identity {
                for rule in options.folders.filter({ $0.path == entry.folder }).flatMap(\.rules) {
                    done.insert(rule.id.uuidString + "/" + identity)
                }
            }
        }
        save()
        isUndoing = false
        if hasMore { await check() }
    }

    private func save() {
        let oldest = now().addingTimeInterval(-Double(options.keepsDiaryFor) * 86_400)
        diary = Array(diary.filter { $0.date > oldest }.prefix(Self.mostEntries))
        do {
            try Files.writePrivately(JSONEncoder().encode(Saved(diary: diary, done: done)), to: file)
        } catch {
            Log.config.error("The diary was not saved: \(error.localizedDescription, privacy: .private)")
        }
    }
}
