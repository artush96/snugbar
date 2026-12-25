import AppKit
import SnugbarCore

/// Connects the clipboard, the saved copies, the shortcut and the history window.
@MainActor
final class HistoryController {
    /// How often copies that became too old are looked for.
    private static let ageCheck = 3600.0
    /// Gives the app in front a moment to get the keyboard back before ⌘V.
    private static let pasteDelay = Duration.milliseconds(80)
    /// Time for the app in front to take one paste before the clipboard changes for the next.
    private static let nextPaste = Duration.milliseconds(300)
    private static let mostOpened = 10
    /// Lets the Mac finish starting first.
    private static let prepareDelay = Duration.seconds(2)
    private nonisolated static let largestScreenshot = 200_000_000

    let model: HistoryModel
    var openSettings: (() -> Void)?
    var allowAccess: (() -> Void)?
    var openTool: ((ToolID) -> Void)?
    var openAllTools: (() -> Void)?
    var skipsNext: Bool {
        get { watcher.skipsNext }
        set { watcher.skipsNext = newValue }
    }

    private let settings: ConfigStore
    private let store: ClipStore
    private let runner: any ActionRunning
    private let openLink: (URL) -> Bool
    private let pasteboard: NSPasteboard
    private let watcher: ClipboardWatcher
    private let screenshots: ScreenshotWatcher
    private let taps = DoubleTapMonitor()
    private let hotKey = HotKey()
    private let reader: WordReader
    private lazy var panel = makePanel()
    private var preparing: Task<Void, Never>?
    var offeredCopies: [Clip]?
    /// Copies are saved one after another, in the order they were made.
    private var saving: Task<Void, Never>?
    private var ageTimer: Timer?

    /// True while the settings window records a shortcut.
    var isSuspended = false {
        didSet { if isSuspended != oldValue { followShortcut() } }
    }

    init(
        settings: ConfigStore, store: ClipStore = ClipStore(), runner: any ActionRunning,
        pasteboard: NSPasteboard = .general, screenshots: ScreenshotWatcher = ScreenshotWatcher(),
        openLink: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }
    ) {
        self.openLink = openLink
        self.settings = settings
        self.store = store
        self.runner = runner
        self.pasteboard = pasteboard
        self.screenshots = screenshots
        watcher = ClipboardWatcher(pasteboard: pasteboard)
        model = HistoryModel(store: store)
        reader = WordReader(store: store)
        watcher.onCopy = { [weak self] in self?.save($0, from: $1) }
        watcher.onAccessChanged = { [weak self] in self?.model.isDenied = !$0 }
        screenshots.onShot = { [weak self] shot in Task { await self?.add(shot) } }
        screenshots.onAccessChanged = { [weak self] in self?.model.isScreenshotFolderDenied = !$0 }
        taps.onDoubleTap = { [weak self] in
            guard let self, !self.isSuspended else { return }
            self.toggle()
        }
        reader.onRead = { [weak self] in Task { await self?.reload() } }
        hotKey.onPress = { [weak self] in self?.toggle() }
        model.onCommand = { [weak self] in self?.handle($0) }
        ClipFiles.removeExports()
        // Left over when Snugbar was forced to quit.
        if settings.settings.clipboard.clearsOnQuit, store.hasFile {
            enqueue { [store] in try await store.clear(keepsPins: true) }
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
        hotKey.stop()
        watcher.stop()
        screenshots.stop()
        reader.stop()
        ageTimer?.invalidate()
        ageTimer = nil
    }

    /// Waits for the last copies to be saved, and clears the history if the user wants that. Call before quitting.
    func finish() async {
        stop()
        await reader.finish()
        ClipFiles.removeExports()
        await saving?.value
        await model.finishChanges()
        if settings.settings.clipboard.clearsOnQuit, store.hasFile { _ = await clear(.unpinned) }
    }

    /// Looks at the screenshot folder again after macOS refused it.
    func retryScreenshots() { screenshots.retry() }

    /// - Parameter icon: the menu bar icon, when that was clicked.
    func toggle(from icon: CGRect? = nil) {
        // Clicking the icon may already have closed the window.
        panel.isVisible || panel.hasJustClosed && icon != nil ? panel.close() : show(from: icon)
    }

    func close() { panel.close() }

    func setPaused(_ isPaused: Bool) { settings.edit { $0.settings.clipboard.isPaused = isPaused } }

    func show(from icon: CGRect? = nil) {
        // Something copied less than a moment ago belongs in the list too.
        if settings.settings.clipboard.savesCopies { watcher.notice() }
        model.canPaste = Permission.isGranted
        if settings.settings.clipboard.maxAge != ClipboardSettings.unlimited { trim() }
        model.reset()
        panel.show(from: icon)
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

    enum ClearRange: CaseIterable {
        case lastHour, lastDay, unpinned, everything

        fileprivate var start: Date? {
            switch self {
            case .lastHour: .now - 3600
            case .lastDay: .now - 86_400
            case .unpinned, .everything: nil
            }
        }
    }

    func clearedCount(_ range: ClearRange) async -> Int {
        guard store.hasFile else { return 0 }
        await saving?.value
        return (try? await store.clearedCount(since: range.start, keepsPins: range != .everything)) ?? 0
    }

    func clear(_ range: ClearRange) async -> Bool {
        await saving?.value
        do {
            try await store.clear(since: range.start, keepsPins: range != .everything)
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
        model.pastesPlain = clipboard.pastesPlain
        model.showsPreview = clipboard.showsPreview
        followShortcut()
        clipboard.savesCopies ? watcher.start() : watcher.stop()
        clipboard.savesScreenshots ? screenshots.start() : screenshots.stop()
        followWords(clipboard)
        model.isOn = clipboard.isOn
        model.isPaused = clipboard.isOn && clipboard.isPaused
        model.key = clipboard.key
        if clipboard.isOn { prepare() }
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

    /// Makes the first opening as quick as the others. Costs nothing while the history is off.
    private func prepare() {
        guard preparing == nil else { return }
        preparing = Task { [weak self] in
            try? await Task.sleep(for: Self.prepareDelay)
            self?.panel.prepare()
        }
    }

    private func followWords(_ clipboard: ClipboardSettings) {
        if clipboard.findsWords { return reader.start() }
        reader.stop()
        guard !clipboard.readsWords, store.hasFile else { return }
        enqueue { [store] in try await store.forgetWords() }
    }

    private func followShortcut() {
        // While a shortcut is being recorded, this one must reach the recorder.
        model.isShortcutTaken = !hotKey.set(isSuspended ? nil : settings.settings.clipboard.shortcut)
    }

    private func trim() {
        guard store.hasFile else { return }
        let limits = ClipLimits(settings.settings.clipboard)
        enqueue { [store] in try await store.trim(to: limits) }
    }

    private func save(_ clip: NewClip, from origin: ClipSource) {
        let limits = ClipLimits(settings.settings.clipboard)
        enqueue { [store] in try await store.add(clip, from: origin, limits: limits) }
        Task {
            await saving?.value
            reader.wake()
            await reload()
        }
    }

    /// The history gets a link to the file. A picture also goes on the clipboard, a recording doesn't.
    private func add(_ shot: ScreenshotWatcher.Shot) async {
        await watcher.finishReading()
        if watcher.skipsNext {
            watcher.skipsNext = false
            return
        }
        save(.files([shot.file]), from: .screenshot)
        guard shot.taken > watcher.lastChange, let picture = await Self.picture(shot.file) else { return }
        // Something may have been copied while the file was read. The newest copy stays.
        guard !watcher.hasUnread, shot.taken > watcher.lastChange else { return }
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
        case .openTool(let id):
            panel.close()
            openTool?(id)
        case .openAllTools:
            panel.close()
            openAllTools?()
        case .allowAccess:
            panel.close()
            allowAccess?()
        case .resume: setPaused(false)
        case .turnOn: settings.edit { $0.settings.clipboard.isOn = true }
        case .use(let clips, let pastes, let plain):
            Task { await use(clips, pastes: pastes && model.canPaste, plain: plain) }
        case .open(let clip): Task { await open(clip) }
        case .reveal(let clip): Task { await reveal(clip) }
        case .copyWords(let clip): Task { await copyWords(clip) }
        }
    }

    private func makePanel() -> HistoryPanel {
        let panel = HistoryPanel(model: model)
        panel.onClose = { [model] in Task { await model.finishChanges() } }
        return panel
    }

    /// Nil when a file is gone. Says so in the window.
    private func contents(of clip: Clip) async -> SavedClip? {
        if let contents = try? await store.contents(of: clip.id), contents != .gone { return contents }
        NSSound.beep()
        await model.load()
        model.missing = clip.id
        return nil
    }

    /// - Parameter reorders: whether these become the newest copies.
    /// - Returns: false when nothing could be used.
    @discardableResult
    private func use(_ clips: [Clip], pastes: Bool, plain: Bool, reorders: Bool = true) async -> Bool {
        // Pasting replaces what is on the clipboard, so it must be in the history first.
        await watcher.finishReading()
        var contents: [SavedClip] = []
        for clip in clips {
            guard let found = await self.contents(of: clip) else { return false }
            contents.append(plain ? found.plain : found)
        }
        contents = SavedClip.joined(contents)
        // One paste takes only one kind of thing, so different kinds follow one another.
        let rounds = pastes ? contents.map { [$0] } : [contents]
        for (index, round) in rounds.enumerated() {
            pasteboard.write(round)
            watcher.skipCurrent()
            let change = pasteboard.changeCount
            if index == 0 {
                panel.close()
                let ids = clips.map(\.id)
                enqueue { [store] in
                    reorders ? try await store.moveToTop(ids) : try await store.setUsed(ids)
                }
            }
            guard pastes else { return true }
            try? await Task.sleep(for: Self.pasteDelay)
            do {
                try await runner.run(.shortcut(ShortcutPreset.paste.shortcut))
            } catch {
                NSSound.beep()
                return true
            }
            guard index < rounds.count - 1 else { return true }
            try? await Task.sleep(for: Self.nextPaste)
            // Something new was copied in the meantime. It must not be lost.
            guard pasteboard.changeCount == change else { return true }
        }
        return true
    }

    private func copyWords(_ clip: Clip) async {
        guard let words = try? await store.words(of: clip.id), !words.isEmpty else { return NSSound.beep() }
        // The watcher sees this as any other copy, so the text also joins the history.
        pasteboard.clearContents()
        pasteboard.setString(words, forType: .string)
        panel.close()
    }

    private func open(_ clip: Clip) async {
        guard let contents = await contents(of: clip) else { return }
        let isOpened: Bool
        switch contents {
        case .files(let files):
            // One by one, as they may belong to different apps.
            isOpened = files.prefix(Self.mostOpened).reduce(true) { result, file in
                if ClipFiles.runsCode(file) {
                    NSWorkspace.shared.activateFileViewerSelecting([file])
                    return result
                }
                return NSWorkspace.shared.open(file) && result
            }
        case .image(let picture):
            let file = ClipFiles.exportForOpening(picture, name: clip.title)
            isOpened = file.map(NSWorkspace.shared.open) ?? false
        case .text(let parts):
            // Not the title, which ends after 200 characters.
            let text = String(decoding: parts[SavedClip.plainType] ?? Data(), as: UTF8.self)
            isOpened = ClipRules.link(in: text).map(openLink) ?? false
        case .gone: return
        }
        isOpened ? panel.close() : NSSound.beep()
    }

    private func reveal(_ clip: Clip) async {
        guard case .files(let files) = await contents(of: clip) else { return }
        NSWorkspace.shared.activateFileViewerSelecting(files)
        panel.close()
    }
}

// MARK: On the trackpad

extension HistoryController: CopyPasting {
    func recentCopies() async -> [Clip]? {
        let clipboard = settings.settings.clipboard
        guard clipboard.isOn else { return nil }
        // Something copied less than a moment ago belongs here too.
        await watcher.finishReading()
        await saving?.value
        guard store.hasFile else { return [] }
        return
            (try? await store.clips(
                matching: "", pinsFirst: false, count: ZoneAction.copyNumbers.upperBound)) ?? []
    }

    func pasteCopy(_ number: Int) async throws(ActionFailure) {
        // Off: the window explains the history and can turn it on.
        guard settings.settings.clipboard.isOn else { return show() }
        var copies = offeredCopies
        if copies == nil { copies = await recentCopies() }
        guard let copies, copies.indices.contains(number - 1) else { throw .notFound }
        // The order stays, so that every button keeps its place.
        let isUsed = await use(
            [copies[number - 1]], pastes: true, plain: settings.settings.clipboard.pastesPlain,
            reorders: false)
        if !isUsed { throw .notFound }
    }

    func use(_ clip: Clip) async {
        await use([clip], pastes: Permission.isGranted, plain: settings.settings.clipboard.pastesPlain)
    }

    func openHistory() { show() }
}
