import AppKit
import ZonePadCore

/// Connects the clipboard, the saved copies, the shortcut and the history window.
@MainActor
final class HistoryController {
    /// How often copies that became too old are looked for.
    private static let ageCheck = 3600.0
    /// Gives the app in front a moment to get the keyboard back before ⌘V.
    private static let pasteDelay = Duration.milliseconds(80)
    private nonisolated static let largestScreenshot = 200_000_000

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
    private let screenshots: ScreenshotWatcher
    private let taps = DoubleTapMonitor()
    private lazy var panel = HistoryPanel(model: model)
    /// Copies are saved one after another, in the order they were made.
    private var saving: Task<Void, Never>?
    private var ageTimer: Timer?

    /// True while the settings window records a shortcut.
    var isSuspended = false

    init(
        settings: ConfigStore, store: ClipStore = ClipStore(), runner: any ActionRunning,
        pasteboard: NSPasteboard = .general, screenshots: ScreenshotWatcher = ScreenshotWatcher()
    ) {
        self.settings = settings
        self.store = store
        self.runner = runner
        self.pasteboard = pasteboard
        self.screenshots = screenshots
        watcher = ClipboardWatcher(pasteboard: pasteboard)
        model = HistoryModel(store: store)
        watcher.onCopy = { [weak self] in self?.save($0) }
        watcher.onAccessChanged = { [weak self] in self?.model.isDenied = !$0 }
        screenshots.onShot = { [weak self] shot in Task { await self?.add(shot) } }
        screenshots.onAccessChanged = { [weak self] in self?.model.isScreenshotFolderDenied = !$0 }
        taps.onDoubleTap = { [weak self] in
            guard let self, !self.isSuspended else { return }
            self.toggle()
        }
        model.onCommand = { [weak self] in self?.handle($0) }
        // Left over when ZonePad was forced to quit.
        if settings.settings.clipboard.clearsOnQuit, store.hasFile {
            enqueue { [store] in try await store.clear() }
        }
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
        screenshots.stop()
        ageTimer?.invalidate()
        ageTimer = nil
    }

    /// Waits for the last copies to be saved, and clears the history if the user wants that. Call before quitting.
    func finish() async {
        stop()
        await saving?.value
        if settings.settings.clipboard.clearsOnQuit, store.hasFile { _ = await clear() }
    }

    /// Looks at the screenshot folder again after macOS refused it.
    func retryScreenshots() { screenshots.retry() }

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
        if settings.settings.clipboard.maxAge != ClipboardSettings.unlimited { trim() }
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

    /// How many copies these settings would delete.
    func removedCount(by settings: ClipboardSettings) async -> Int {
        guard store.hasFile else { return 0 }
        await saving?.value
        return (try? await store.removedCount(by: ClipLimits(settings))) ?? 0
    }

    func usedSpace() async -> Int {
        guard store.hasFile else { return 0 }
        return (try? await store.usedSpace()) ?? 0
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
        watcher.settings = clipboard
        model.returnPastes = clipboard.returnPastes
        clipboard.savesCopies ? watcher.start() : watcher.stop()
        clipboard.savesScreenshots ? screenshots.start() : screenshots.stop()
        model.isOn = clipboard.isOn
        model.isPaused = clipboard.isOn && clipboard.isPaused
        model.key = clipboard.key
        trim()
        ageTimer?.invalidate()
        ageTimer = nil
        guard clipboard.maxAge != ClipboardSettings.unlimited else { return }
        let timer = Timer(timeInterval: Self.ageCheck, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.trim() }
        }
        timer.tolerance = Self.ageCheck / 10
        RunLoop.main.add(timer, forMode: .common)
        ageTimer = timer
    }

    private func trim() {
        guard store.hasFile else { return }
        let limits = ClipLimits(settings.settings.clipboard)
        enqueue { [store] in try await store.trim(to: limits) }
    }

    private func save(_ clip: NewClip) {
        let limits = ClipLimits(settings.settings.clipboard)
        enqueue { [store] in try await store.add(clip, limits: limits) }
        Task {
            await saving?.value
            await reload()
        }
    }

    /// The history gets a link to the file. A picture also goes on the clipboard, a recording doesn't.
    private func add(_ shot: ScreenshotWatcher.Shot) async {
        watcher.check()
        if watcher.skipsNext {
            watcher.skipsNext = false
            return
        }
        save(.files([shot.file]))
        guard shot.taken > watcher.lastChange, let picture = await Self.picture(shot.file) else { return }
        // Something may have been copied while the file was read. The newest copy stays.
        watcher.check()
        guard shot.taken > watcher.lastChange else { return }
        pasteboard.write(picture, from: shot.file)
        // As old as the screenshot, so a second one taken before this moment still replaces it.
        watcher.skipCurrent(at: shot.taken)
    }

    private nonisolated static func picture(_ file: URL) async -> Data? {
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            size <= largestScreenshot,
            let data = try? Data(contentsOf: file), ClipFiles.size(of: data) != nil
        else { return nil }
        return data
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
