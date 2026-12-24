import AppKit
import ZonePadCore

/// Connects the clipboard, the saved copies, the shortcut and the history window.
@MainActor
final class HistoryController {
    /// Gives the app in front a moment to get the keyboard back before ⌘V.
    private static let pasteDelay = Duration.milliseconds(80)

    let model: HistoryModel
    var openSettings: (() -> Void)?
    var allowAccess: (() -> Void)?
    var skipsNext: Bool {
        get { watcher.skipsNext }
        set { watcher.skipsNext = newValue }
    }

    private let settings: ConfigStore
    private let store: ClipStore
    private let runner: any ActionRunning
    private let pasteboard: NSPasteboard
    private let watcher: ClipboardWatcher
    private let taps = DoubleTapMonitor()
    private lazy var panel = HistoryPanel(model: model)
    /// Copies are saved one after another, in the order they were made.
    private var saving: Task<Void, Never>?

    /// True while the settings window records a shortcut.
    var isSuspended = false

    init(
        settings: ConfigStore, store: ClipStore = ClipStore(), runner: any ActionRunning,
        pasteboard: NSPasteboard = .general
    ) {
        self.settings = settings
        self.store = store
        self.runner = runner
        self.pasteboard = pasteboard
        watcher = ClipboardWatcher(pasteboard: pasteboard)
        model = HistoryModel(store: store)
        watcher.onCopy = { [weak self] in self?.save($0) }
        watcher.onAccessChanged = { [weak self] in self?.model.isDenied = !$0 }
        taps.onDoubleTap = { [weak self] in
            guard let self, !self.isSuspended else { return }
            self.toggle()
        }
        model.onCommand = { [weak self] in self?.handle($0) }
        followSettings()
    }

    /// Listens for the double tap. Safe to call again, for example after permission is granted.
    func start() {
        guard Permission.isGranted else { return }
        taps.start()
    }

    func stop() {
        taps.stop()
        watcher.stop()
    }

    /// - Parameter icon: the menu bar icon, when that was clicked.
    func toggle(below icon: CGRect? = nil) {
        // Clicking the icon may already have closed the window.
        panel.isVisible || panel.hasJustClosed && icon != nil ? panel.close() : show(below: icon)
    }

    func close() { panel.close() }

    func setPaused(_ isPaused: Bool) { settings.edit { $0.settings.clipboard.isPaused = isPaused } }

    func show(below icon: CGRect? = nil) {
        // Something copied less than a moment ago belongs in the list too.
        if settings.settings.clipboard.savesCopies { watcher.check() }
        model.canPaste = Permission.isGranted
        model.reset()
        panel.show(below: icon)
        Task {
            await model.load()
            guard let saving else { return }
            await saving.value
            await model.load()
        }
    }

    // MARK: For the settings window

    /// How many copies a lower limit would delete.
    func removedCount(byLimit limit: Int) async -> Int {
        guard limit != ClipboardSettings.unlimited else { return 0 }
        return max(0, ((try? await store.count()) ?? 0) - limit)
    }

    func clear() async -> Bool {
        await saving?.value
        do {
            try await store.clear()
            return true
        } catch {
            return false
        }
    }

    // MARK: Inside

    private func followSettings() {
        let clipboard = withObservationTracking {
            settings.settings.clipboard
        } onChange: { [weak self] in
            Task { @MainActor in self?.followSettings() }
        }
        taps.key = clipboard.key
        clipboard.savesCopies ? watcher.start() : watcher.stop()
        model.isOn = clipboard.isOn
        model.isPaused = clipboard.isOn && clipboard.isPaused
        model.key = clipboard.key
        guard clipboard.isOn else { return }
        enqueue { [store] in try await store.trim(to: ClipLimits(count: clipboard.limit)) }
    }

    private func save(_ clip: NewClip) {
        let limits = ClipLimits(count: settings.settings.clipboard.limit)
        enqueue { [store] in try await store.add(clip, limits: limits) }
        Task {
            await saving?.value
            await reload()
        }
    }

    /// Shows what is new, if anyone is looking.
    private func reload() async {
        if panel.isVisible { await model.load() }
    }

    private func enqueue(_ work: @escaping @Sendable () async throws -> Void) {
        let previous = saving
        saving = Task {
            await previous?.value
            do {
                try await work()
                model.isSaving = true
            } catch {
                model.isSaving = false
            }
        }
    }

    private func handle(_ command: HistoryModel.Command) {
        switch command {
        case .close: panel.close()
        case .openSettings:
            panel.close()
            openSettings?()
        case .allowAccess:
            panel.close()
            allowAccess?()
        case .resume: setPaused(false)
        case .turnOn: settings.edit { $0.settings.clipboard.isOn = true }
        case .use(let clip, let pastes): Task { await use(clip, pastes: pastes) }
        }
    }

    private func use(_ clip: Clip, pastes: Bool) async {
        let contents = try? await store.contents(of: clip.id)
        guard let contents, contents != .gone else {
            NSSound.beep()
            model.missing = clip.id
            await model.load()
            return
        }
        pasteboard.write(contents)
        watcher.skipCurrent()
        panel.close()
        enqueue { [store] in try await store.moveToTop(clip.id) }
        guard pastes, model.canPaste else { return }
        try? await Task.sleep(for: Self.pasteDelay)
        do {
            try await runner.run(.shortcut(ShortcutPreset.paste.shortcut))
        } catch {
            NSSound.beep()
        }
    }
}
