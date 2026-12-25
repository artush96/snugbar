import Foundation
import Observation
import SnugbarCore

/// What the history window shows.
@MainActor
@Observable
final class HistoryModel {
    enum Command: Equatable {
        case close, openSettings, turnOn, resume, allowAccess
        case openTool(ToolID)
        case openAllTools
        case use([Clip], pastes: Bool, plain: Bool)
        /// Opens a link, a picture or files in their own app.
        case open(Clip)
        /// Shows files in Finder.
        case reveal(Clip)
        /// Puts the words in a picture on the clipboard.
        case copyWords(Clip)
    }

    private static let page = 100

    var query = "" {
        didSet { if query != oldValue { search() } }
    }
    var filter = HistoryFilter.all {
        didSet { if filter != oldValue { search() } }
    }
    private(set) var clips: [Clip] = []
    private(set) var selection: Clip.ID?
    /// Copies chosen together, in the order they were chosen.
    private(set) var marked: [Clip.ID] = []
    /// The copy that is getting a name, typed in the search field's place.
    private(set) var naming: Clip.ID?
    var name = ""
    private(set) var hasLoaded = false
    /// Changes each time the window opens, to put the cursor back in the search field.
    private(set) var openCount = 0

    /// The tools, which can take the place of the list.
    @ObservationIgnored var picker: ToolPicker?
    var showsTools: Bool { picker?.isShown == true }

    var isOn = false
    var isPaused = false
    var key = HistoryKey.command
    /// macOS is set to ask before, or forbid, reading the clipboard.
    var isDenied = false
    var isScreenshotFolderDenied = false
    /// The shortcut from the settings belongs to another app.
    var isShortcutTaken = false
    /// False when the last copy could not be written to disk.
    var isSaving = true
    /// The saved copies could not be read. That is not the same as having none.
    private(set) var isUnreadable = false
    var canPaste = true
    /// Whether Return pastes or only copies.
    var returnPastes = true
    /// Whether formatting is left out. ⇧Return does the other one.
    var pastesPlain = false
    /// Whether resting the pointer on a row shows the whole copy.
    var showsPreview = true
    /// The copy that could not be used because its files are gone.
    var missing: Clip.ID?

    @ObservationIgnored var onCommand: ((Command) -> Void)?
    /// The pointer moved on a row, or left it.
    @ObservationIgnored var onPoint: ((Clip, _ isInside: Bool) -> Void)?
    /// The rows changed without the pointer.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let store: ClipStore
    @ObservationIgnored private var wanted = HistoryModel.page
    @ObservationIgnored private var searching: Task<Void, Never>?
    /// Changes to saved copies, one after another.
    @ObservationIgnored private var changing: Task<Void, Never>?
    /// What was deleted since the window opened, the last one at the end.
    private var deletions: [[Clip.ID]] = []

    init(store: ClipStore) {
        self.store = store
    }

    func reset() {
        picker?.isShown = false
        naming = nil
        query = ""
        filter = .all
        wanted = Self.page
        selection = nil
        marked = []
        missing = nil
        openCount += 1
    }

    func load() async {
        let (query, filter) = (query, filter)
        let found: [Clip]
        do {
            found = try await store.clips(matching: query, filter: filter, count: wanted)
            isUnreadable = false
        } catch {
            isSaving = false
            isUnreadable = true
            found = []
        }
        guard !Task.isCancelled, query == self.query, filter == self.filter else { return }
        if clips.map(\.id) != found.map(\.id) { onChange?() }
        clips = found
        hasLoaded = true
        let known = Set(found.map(\.id))
        marked.removeAll { !known.contains($0) }
        guard selection.map(known.contains) != true else { return }
        // Pins come first in the list, but Return on a fresh window uses the last copy, as before.
        let isFresh = query.isEmpty && filter == .all
        selection = (isFresh ? found.max { $0.recency < $1.recency } : found.first)?.id
    }

    /// Loads more when the list is nearly at its end.
    func showed(_ clip: Clip) {
        guard clips.count == wanted, clip.id == clips.last?.id else { return }
        wanted += Self.page
        search(keepsPlace: true)
    }

    /// Nil when the copy is gone.
    func details(of clip: Clip) async -> ClipDetails? { try? await store.details(of: clip.id) }

    // MARK: Choosing

    var selected: Clip? { clips.first { $0.id == selection } }

    /// What an action is about: the copies chosen together, or else the selected one.
    var targets: [Clip] {
        guard !marked.isEmpty else { return selected.map { [$0] } ?? [] }
        return marked.compactMap { id in clips.first { $0.id == id } }
    }

    func move(by step: Int) {
        marked = []
        guard let index = clips.firstIndex(where: { $0.id == selection }) else { return }
        selection = clips[min(max(index + step, 0), clips.count - 1)].id
    }

    /// Adds the next row to the chosen ones. Going back takes the last one out again.
    func extend(by step: Int) {
        guard let index = clips.firstIndex(where: { $0.id == selection }),
            clips.indices.contains(index + step)
        else { return }
        let (here, next) = (clips[index].id, clips[index + step].id)
        if marked.isEmpty { marked = [here] }
        if marked.contains(next) {
            marked.removeAll { $0 == here }
        } else {
            marked.append(next)
        }
        selection = next
    }

    /// Adds or removes one row.
    func toggle(_ clip: Clip) {
        selection = clip.id
        if marked.contains(clip.id) {
            marked.removeAll { $0 == clip.id }
        } else {
            marked.append(clip.id)
        }
    }

    /// Adds every row from the selected one to this one.
    func extend(to clip: Clip) {
        guard let start = clips.firstIndex(where: { $0.id == selection }),
            let end = clips.firstIndex(where: { $0.id == clip.id })
        else { return }
        for index in stride(from: start, through: end, by: start <= end ? 1 : -1)
        where !marked.contains(clips[index].id) {
            marked.append(clips[index].id)
        }
        selection = clip.id
    }

    /// Before a menu opens on a row.
    func point(at clip: Clip) {
        if !marked.contains(clip.id) { marked = [] }
        selection = clip.id
    }

    // MARK: Actions

    /// Nil does what the settings say.
    func use(_ clip: Clip? = nil, pastes: Bool? = nil, plain: Bool? = nil) {
        if let clip {
            marked = []
            selection = clip.id
        }
        let targets = targets
        guard !targets.isEmpty else { return }
        onCommand?(.use(targets, pastes: pastes ?? returnPastes, plain: plain ?? pastesPlain))
    }

    /// - Parameter number: 1 for the first row.
    func use(row number: Int) {
        if clips.indices.contains(number - 1) { use(clips[number - 1]) }
    }

    func open(_ clip: Clip? = nil) {
        if let clip = clip ?? single, clip.canOpen { onCommand?(.open(clip)) }
    }

    func reveal() {
        if let clip = single, clip.kind == .files { onCommand?(.reveal(clip)) }
    }

    private var single: Clip? { targets.count == 1 ? targets.first : nil }

    func copyWords() {
        if targets.count == 1, let clip = targets.first, clip.hasWords { onCommand?(.copyWords(clip)) }
    }

    /// Pins all, or unpins when all are pinned.
    func togglePin() {
        let targets = targets
        guard !targets.isEmpty else { return }
        let isPinned = !targets.allSatisfy(\.isPinned)
        // Those that are pinned already keep their place.
        let ids = targets.filter { $0.isPinned != isPinned }.map(\.id)
        change { try await $0.setPinned(ids, isPinned) }
    }

    /// Pins are always the first rows.
    var pinCount: Int { clips.prefix(while: \.isPinned).count }

    /// Moves the selected pin one place up (-1) or down (1).
    func movePin(by step: Int) {
        guard let index = clips.firstIndex(where: { $0.id == selection }), clips[index].isPinned else {
            return
        }
        marked = []
        movePin(at: index, to: index + step)
    }

    func movePin(at index: Int, to place: Int) {
        let pins = 0..<pinCount
        guard index != place, pins.contains(index), pins.contains(place) else { return }
        let pin = clips.remove(at: index)
        clips.insert(pin, at: place)
        let ids = clips[pins].map(\.id)
        change { try await $0.setPinOrder(ids) }
    }

    func delete() {
        let ids = targets.map(\.id)
        guard let first = clips.firstIndex(where: { ids.contains($0.id) }) else { return }
        // The next row that stays, or the one before.
        let next =
            clips[first...].first { !ids.contains($0.id) } ?? clips[..<first].last { !ids.contains($0.id) }
        clips.removeAll { ids.contains($0.id) }
        marked = []
        selection = next?.id
        deletions.append(ids)
        change { try await $0.setDeleted(ids, true) }
    }

    var canUndo: Bool { !deletions.isEmpty }

    func undo() {
        guard let ids = deletions.popLast() else { return }
        change(selecting: ids.first) { try await $0.setDeleted(ids, false) }
    }

    /// Really deletes what can no longer be brought back. Waits for changes that are still being saved.
    func finishChanges() async {
        if canUndo {
            deletions = []
            change { try await $0.purge() }
        }
        await changing?.value
    }

    func toggleTools() {
        guard let picker else { return }
        naming = nil
        onChange?()
        picker.isShown.toggle()
    }

    /// What the settings button means here.
    func openSettings() { onCommand?(showsTools ? .openAllTools : .openSettings) }

    /// The first Escape stops naming, the next ones let go of chosen rows, clear the search and close.
    func cancel() {
        if let picker, picker.isShown {
            if picker.query.isEmpty { picker.isShown = false } else { picker.query = "" }
        } else if naming != nil {
            naming = nil
        } else if !marked.isEmpty {
            marked = []
        } else if !query.isEmpty {
            query = ""
        } else {
            onCommand?(.close)
        }
    }

    // MARK: Naming

    /// Only pinned copies have names: the others come and go.
    func startNaming() {
        guard targets.count == 1, let clip = targets.first, clip.isPinned else { return }
        marked = []
        selection = clip.id
        name = clip.name
        naming = clip.id
    }

    func saveName() {
        guard let id = naming else { return }
        let name = ClipRules.title(of: name)
        naming = nil
        change { try await $0.setName(id, name) }
    }

    // MARK: Inside

    /// - Parameter id: the row to select once the change is saved.
    private func change(
        selecting id: Clip.ID? = nil, _ work: @escaping @Sendable (ClipStore) async throws -> Void
    ) {
        let previous = changing
        changing = Task {
            await previous?.value
            do { try await work(store) } catch { isSaving = false }
            if let id { selection = id }
            await load()
        }
    }

    private func search(keepsPlace: Bool = false) {
        if !keepsPlace {
            wanted = Self.page
            selection = nil
            marked = []
        }
        searching?.cancel()
        searching = Task { await load() }
    }
}
