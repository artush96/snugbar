import Foundation
import Observation
import ZonePadCore

/// What the history window shows.
@MainActor
@Observable
final class HistoryModel {
    enum Command: Equatable {
        case close, openSettings, turnOn, resume, allowAccess
        case use(Clip, pastes: Bool)
    }

    private static let page = 100

    var query = "" {
        didSet { if query != oldValue { search() } }
    }
    private(set) var clips: [Clip] = []
    private(set) var selection: Clip.ID?
    private(set) var hasLoaded = false
    /// Changes each time the window opens, to put the cursor back in the search field.
    private(set) var openCount = 0

    var isOn = false
    var isPaused = false
    var key = HistoryKey.command
    /// macOS is set to ask before, or forbid, reading the clipboard.
    var isDenied = false
    var isScreenshotFolderDenied = false
    /// False when the last copy could not be written to disk.
    var isSaving = true
    var canPaste = true
    /// Whether Return pastes or only copies.
    var returnPastes = true
    /// The copy that could not be used because its files are gone.
    var missing: Clip.ID?

    @ObservationIgnored var onCommand: ((Command) -> Void)?
    @ObservationIgnored private let store: ClipStore
    @ObservationIgnored private var wanted = HistoryModel.page
    @ObservationIgnored private var searching: Task<Void, Never>?

    init(store: ClipStore) {
        self.store = store
    }

    func reset() {
        query = ""
        wanted = Self.page
        selection = nil
        missing = nil
        openCount += 1
    }

    func load() async {
        let query = query
        let found: [Clip]
        do {
            found = try await store.clips(matching: query, count: wanted)
        } catch {
            isSaving = false
            found = []
        }
        guard !Task.isCancelled, query == self.query else { return }
        clips = found
        hasLoaded = true
        if !found.contains(where: { $0.id == selection }) { selection = found.first?.id }
    }

    /// Loads more when the list is nearly at its end.
    func showed(_ clip: Clip) {
        guard clips.count == wanted, clip.id == clips.last?.id else { return }
        wanted += Self.page
        search(keepsPlace: true)
    }

    func move(by step: Int) {
        guard let index = clips.firstIndex(where: { $0.id == selection }) else { return }
        selection = clips[min(max(index + step, 0), clips.count - 1)].id
    }

    /// - Parameter pastes: nil does what the settings say.
    func use(_ clip: Clip? = nil, pastes: Bool? = nil) {
        guard let clip = clip ?? clips.first(where: { $0.id == selection }) else { return }
        selection = clip.id
        onCommand?(.use(clip, pastes: pastes ?? returnPastes))
    }

    /// The first Escape clears the search, the next one closes.
    func cancel() {
        if query.isEmpty { onCommand?(.close) } else { query = "" }
    }

    private func search(keepsPlace: Bool = false) {
        if !keepsPlace {
            wanted = Self.page
            selection = nil
        }
        searching?.cancel()
        searching = Task { await load() }
    }
}
