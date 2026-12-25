import AppKit
import Observation
import SnugbarCore
import UniformTypeIdentifiers

/// Which app opens a kind of file. Tests replace it, so they never change the user's Mac.
@MainActor
protocol FileOwning: AnyObject {
    /// The bundle ID.
    func owner(of type: String) -> String?
    func setOwner(_ app: String, of type: String) async -> Bool
}

final class FileOwners: FileOwning {
    func owner(of type: String) -> String? {
        UTType(type).flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }
            .flatMap { Bundle(url: $0)?.bundleIdentifier }
    }

    func setOwner(_ app: String, of type: String) async -> Bool {
        guard let type = UTType(type),
            let url = app == Bundle.main.bundleIdentifier
                ? Bundle.main.bundleURL : NSWorkspace.shared.urlForApplication(withBundleIdentifier: app)
        else { return false }
        return (try? await NSWorkspace.shared.setDefaultApplication(at: url, toOpen: type)) != nil
    }
}

/// Makes a folder out of an archive, and an archive out of files.
@MainActor
@Observable
final class Archives: Tool {
    enum State: Equatable {
        case empty, reading, ready, working
        case done(URL, isComplete: Bool)
        case failed(ArchiveFailure)
    }

    private(set) var state = State.empty
    private(set) var file: URL?
    private(set) var contents: ArchiveContents?
    /// Places in the list. Everything is chosen at first.
    private(set) var chosen: Set<Int> = []
    /// 0 to 1, or nil when it isn't known.
    private(set) var progress: Double?
    private(set) var waiting: [URL] = []
    /// The archive couldn't be moved to the Trash.
    private(set) var keptArchive = false
    /// macOS didn't let Snugbar open this kind.
    private(set) var refusedType: ArchiveType?
    var password = ""
    var encoding = NameEncoding.automatic {
        didSet { if encoding != oldValue, file != nil, !isBusy { Task { await read() } } }
    }
    let removed: RemovedFiles

    @ObservationIgnored let settings: ConfigStore
    @ObservationIgnored private let program: ArchiveProgram
    @ObservationIgnored private let owners: any FileOwning
    @ObservationIgnored private let openWindow: () -> Void
    @ObservationIgnored private let reveal: ([URL]) -> Void
    @ObservationIgnored private let appID: String
    @ObservationIgnored private var isStopped = false
    /// Files from a double-click are unpacked without a window, unless there is a question.
    @ObservationIgnored private var isQuiet = false
    @ObservationIgnored private var results: [URL] = []
    @ObservationIgnored var isSuspended = false

    init(
        settings: ConfigStore, program: ArchiveProgram = ArchiveProgram(),
        owners: any FileOwning = FileOwners(), appID: String = Bundle.main.bundleIdentifier ?? "",
        folder: URL = ConfigStore.defaultFile.deletingLastPathComponent().appending(path: "Archives"),
        home: String = Files.home, trash: @escaping RemovedFiles.Trash = RemovedFiles.moveToTrash,
        reveal: @escaping ([URL]) -> Void = { NSWorkspace.shared.activateFileViewerSelecting($0) },
        openWindow: @escaping () -> Void = {}
    ) {
        self.settings = settings
        self.program = program
        self.owners = owners
        self.appID = appID
        self.reveal = reveal
        self.openWindow = openWindow
        removed = RemovedFiles(file: folder.appending(path: "removed.json"), home: home, trash: trash)
    }

    private var options: ArchiveSettings { settings.settings.archives }
    var isBusy: Bool { state == .reading || state == .working }

    func run(_ action: ToolAction) throws(ActionFailure) {}
    func settingsChanged() {}

    func stop() {
        isStopped = true
        waiting = []
        program.stop()
    }

    /// Gives the file types back to the apps that had them.
    func forget() {
        removed.forget()
        Task { [self] in for type in options.types { await release(type) } }
    }

    // MARK: Opening

    /// - Parameter isQuiet: from a double-click in the Finder.
    func open(_ files: [URL], isQuiet: Bool) {
        let archives = files.filter { ArchiveRules.isArchive($0.lastPathComponent) }
        guard !archives.isEmpty else {
            guard !isBusy else { return }
            clear()
            state = .failed(.notReadable)
            return openWindow()
        }
        waiting += archives
        guard !isBusy else { return }
        self.isQuiet = isQuiet && !options.looksFirst
        results = []
        if !self.isQuiet { openWindow() }
        Task { await next() }
    }

    private func next() async {
        guard !isStopped, !isBusy, !waiting.isEmpty else { return }
        let next = waiting.removeFirst()
        clear()
        file = next
        await read()
        if isQuiet, state == .ready { await unpack() }
    }

    func clear() {
        guard !isBusy else { return }
        file = nil
        contents = nil
        chosen = []
        password = ""
        encoding = .automatic
        keptArchive = false
        state = .empty
    }

    /// Goes on with the next archive in line, or to an empty window.
    func close() {
        guard !isBusy else { return }
        if waiting.isEmpty { clear() } else { Task { await next() } }
    }

    /// The window closed. What is being unpacked goes on.
    func windowClosed() {
        guard !isBusy else { return }
        waiting = []
        clear()
    }

    private func read() async {
        guard let file else { return }
        state = .reading
        do {
            let contents = try await program.list(file, encoding: encoding)
            self.contents = contents
            chosen = Set(contents.entries.indices)
            state = .ready
        } catch {
            contents = nil
            fail(error)
        }
    }

    func choose(_ places: [Int], _ isChosen: Bool) {
        if isChosen { chosen.formUnion(places) } else { chosen.subtract(places) }
    }

    // MARK: Unpacking

    /// - Parameter allowsLarge: the user saw how large it gets.
    func unpack(allowsLarge: Bool = false) async {
        guard let file, let contents, !isBusy, !chosen.isEmpty else { return }
        if contents.hasOddNames { return fail(.oddNames) }
        let entries = contents.entries
        let isAll = chosen.count == entries.count
        let size = ArchiveRules.total(of: entries.indices.filter(chosen.contains).map { entries[$0] })
        guard allowsLarge || size <= ArchiveRules.quietLimit(packed: contents.packed) else {
            return fail(.tooLarge(size))
        }
        state = .working
        progress = 0
        let folder = options.folder.map { URL(filePath: $0) } ?? file.deletingLastPathComponent()
        var request = ArchiveProgram.Request(file: file, folder: folder)
        request.encoding = encoding
        request.password = password
        request.alwaysMakesFolder = options.alwaysMakesFolder
        request.allowsLarge = allowsLarge
        // A chosen folder would bring everything in it along.
        if !isAll {
            request.names = entries.indices.filter { chosen.contains($0) && !entries[$0].isFolder }
                .map { entries[$0].name }
        }
        let expected = max(chosen.count, 1)
        do {
            let result = try await program.unpack(request) { [weak self] done in
                self?.progress = min(Double(done) / Double(expected), 1)
            }
            if options.trashesArchive, result.isComplete, isAll, let mark = FileMark(Self.path(of: file)) {
                keptArchive =
                    await !removed.remove([(mark, contents.packed)], title: file.lastPathComponent).isEmpty
            }
            results.append(result.place)
            state = .done(result.place, isComplete: result.isComplete)
            if !result.isComplete || keptArchive { openWindow() }
            if isQuiet, !waiting.isEmpty { return await next() }
            if options.showsResult { reveal(results) }
            results = []
        } catch {
            fail(error)
        }
    }

    private static func path(of file: URL) -> String { file.path(percentEncoded: false) }

    func cancel() {
        waiting = []
        program.stop()
    }

    private func fail(_ failure: ArchiveFailure) {
        if failure == .stopped {
            state = contents == nil ? .empty : .ready
            return
        }
        state = .failed(failure)
        // Nobody would see it otherwise.
        if !isStopped { openWindow() }
    }

    /// After the user answered: another password, or other names.
    func tryAgain() async {
        guard !isBusy else { return }
        contents == nil ? await read() : await unpack()
    }

    // MARK: Packing

    /// - Parameter files: from one folder. Others are left out, because names could meet.
    func pack(_ files: [URL], asZip: Bool) async {
        guard !isBusy, let first = files.first else { return }
        clear()
        let folder = first.deletingLastPathComponent()
        state = .working
        progress = nil
        do {
            let place = try await program.pack(
                files.filter { $0.deletingLastPathComponent() == folder }, asZip: asZip)
            state = .done(place, isComplete: files.allSatisfy { $0.deletingLastPathComponent() == folder })
            if options.showsResult { reveal([place]) }
        } catch {
            fail(error)
        }
    }

    func putBack(_ id: UUID) async { _ = await removed.putBack(id) }

    // MARK: Opening by double-click

    func setOpens(_ type: ArchiveType, _ isOn: Bool) async {
        refusedType = nil
        guard isOn else { return await release(type) }
        var isDone = false
        for name in type.identifiers {
            let owner = owners.owner(of: name)
            guard owner != appID else {
                isDone = true
                continue
            }
            guard await owners.setOwner(appID, of: name) else { continue }
            isDone = true
            if let owner { settings.edit { $0.settings.archives.ownersBefore[name] = owner } }
        }
        guard isDone else {
            refusedType = type
            return
        }
        settings.edit { $0.settings.archives.types.insert(type) }
    }

    private func release(_ type: ArchiveType) async {
        for name in type.identifiers {
            // Another app may have taken it in the meantime. That was the user's choice.
            if let before = options.ownersBefore[name], owners.owner(of: name) == appID {
                _ = await owners.setOwner(before, of: name)
            }
            settings.edit { $0.settings.archives.ownersBefore[name] = nil }
        }
        settings.edit { $0.settings.archives.types.remove(type) }
    }
}
