import AppKit
import SnugbarCore

/// Connects the key, the trackpad, the pointer and the actions. The rules live in `PadMachine`.
@MainActor
final class PadController {
    /// Quick shortcuts such as Right Command-C finish before this, so the pad doesn't flash.
    private static let revealDelay = Duration.milliseconds(140)
    /// How long an always-on pad stays on screen after use.
    private static let showTime = Duration.milliseconds(900)
    /// Fingers that land this soon after a key press are probably still typing, in seconds.
    private static let typingPause = 0.5
    /// Players report a jump late. A skip this soon after another, in seconds, counts from where that one went.
    private static let skipMemory = 1.0
    private static let wakeDelay = Duration.milliseconds(1500)
    private static let restCheckInterval = 0.25
    /// A finger that is down is reported many times a second. This much silence means the report was lost.
    private static let silenceLimit = 0.5
    private static let enabledKey = "isEnabled"
    private static let lastLayoutKey = "lastLayout"

    private enum Mode { case off, alwaysOn, hold }
    private enum Pause { case sleep, otherUser, lockScreen }

    /// A slide that changes a level at once, and how to take that back.
    private struct LevelSlide {
        let slider: EdgeSlider
        let restore: (@MainActor () -> Void)?
        var steps = 0
    }

    /// A slide through media. Reading where it starts takes a moment, and a quick slide may end before that.
    private struct Scrub {
        let start: Task<MediaTime?, Never>
        var steps = 0
    }

    let model: PadModel
    /// Told the name of each button that was used.
    var onUse: ((String) -> Void)?

    private let touches = TouchReader()
    private let keys = HoldKeyMonitor()
    private let pointer = PointerGuard()
    private let runner: any ActionRunning
    private weak var copies: (any CopyPasting)?
    private let defaults: UserDefaults
    private var lastUsedLayout: UUID?
    private var machine = PadMachine(surface: .grid(PadShape(grid: .large)))
    private var mode = Mode.off
    private var isRunning = false
    private var pauses: Set<Pause> = []
    /// A control pad reached with "Go to layout" from the one chosen in settings.
    private var jump: (from: UUID, to: UUID)?
    private var reveal: Task<Void, Never>?
    private var hide: Task<Void, Never>?
    private var restCheck: Timer?
    private var lastFrame: TimeInterval = 0
    private var scrub: Scrub?
    private var levelSlide: LevelSlide?
    private var cancelNote: Task<Void, Never>?
    /// Taps on the skip buttons run one after another, so quick ones add up.
    private var skips: Task<Void, Never>?
    private var waitingSkips = 0
    private var lastSkip: (end: MediaTime, at: TimeInterval)?
    private var observers: [any NSObjectProtocol] = []

    /// True while the settings window records a shortcut, so the hold key can be part of it.
    var isSuspended = false {
        didSet { if isSuspended { keys.endHold() } }
    }

    init(
        model: PadModel, runner: any ActionRunning, copies: (any CopyPasting)? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.copies = copies
        self.model = model
        self.runner = runner
        self.defaults = defaults
        model.isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        lastUsedLayout = defaults.string(forKey: Self.lastLayoutKey).flatMap(UUID.init)
        model.layoutID = model.store.configuration.startLayout(forApp: nil, lastUsed: lastUsedLayout).id
        keys.onSignal = { [weak self] in self?.handle($0) }
        touches.onDevicesChanged = { [weak self] in self?.restartAlwaysOn() }
        followSettings()
        pauseWithTheSession()
    }

    func setEnabled(_ enabled: Bool) {
        model.isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
        enabled ? start() : stop()
    }

    /// Safe to call again, for example after permission is granted.
    func start() {
        guard model.isEnabled else { return }
        guard Permission.isGranted else {
            model.problem = .needsPermission
            return
        }
        do {
            try pointer.install()
        } catch {
            Log.input.error("Pointer tap refused")
            model.problem = .pointerGuardUnavailable
            return
        }
        model.problem = nil
        isRunning = true
        keys.start()
        updateAlwaysOn()
    }

    func stop() {
        isRunning = false
        keys.stop()
        updateAlwaysOn()
        pointer.uninstall()
    }

    private func followSettings() {
        let settings = withObservationTracking {
            model.store.settings
        } onChange: { [weak self] in
            Task { @MainActor in self?.followSettings() }
        }
        keys.key = settings.holdKey
        pointer.swipeAxis = settings.swipe.axis
        machine.edges = [.left: settings.leftEdge, .right: settings.rightEdge].filter { $0.value != .off }
        updateAlwaysOn()
    }

    private func handle(_ signal: HoldKeyMonitor.Signal) {
        switch signal {
        case .pressed:
            if !isSuspended { beginHold() }
        case .released, .interrupted:
            endHold()
        case .typed:
            machine.quietUntil = now + Self.typingPause
        }
    }

    // MARK: Holding the key

    private func beginHold() {
        guard mode != .hold, readTrackpad() else { return }
        letGo()
        mode = .hold
        model.isAlwaysOn = false
        let frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        model.layoutID = model.store.configuration.startLayout(forApp: frontApp, lastUsed: lastUsedLayout).id
        machine.allowsSwipes = true
        machine.quietUntil = 0
        machine.setSurface(model.layout.surface)
        machine.press()
        pointer.begin()
        offerCopies()
        reveal = Task { [weak self] in
            try? await Task.sleep(for: Self.revealDelay)
            guard !Task.isCancelled else { return }
            self?.showPad()
        }
    }

    private func endHold() {
        guard mode == .hold else { return }
        reveal?.cancel()
        reveal = nil
        letGo()
        pointer.end()
        mode = .off
        copies?.offeredCopies = nil
        updateAlwaysOn()
        if mode == .off { touches.stop() }
    }

    // MARK: Always on

    /// The control pad to run without the key, if any.
    private var alwaysOnLayout: PadLayout? {
        guard let chosen = model.store.configuration.alwaysOnLayout else { return nil }
        guard let jump, jump.from == chosen.id else { return chosen }
        return model.layouts.first { $0.id == jump.to && $0.style == .controls } ?? chosen
    }

    /// Starts, changes or ends always on, whichever the settings and the Mac's state ask for.
    private func updateAlwaysOn() {
        guard mode != .hold else { return }
        guard isRunning, pauses.isEmpty, let layout = alwaysOnLayout else {
            guard mode == .alwaysOn else { return }
            letGo()
            touches.stop()
            mode = .off
            model.isAlwaysOn = false
            return
        }
        if mode == .off {
            guard readTrackpad() else { return }
            machine.allowsSwipes = false
            machine.setSurface(layout.surface)
            machine.press()
            mode = .alwaysOn
            model.isAlwaysOn = true
        } else if machine.surface != layout.surface {
            machine.setSurface(layout.surface)
        }
        model.layoutID = layout.id
    }

    /// Reads a changed set of trackpads, or the same ones again after sleep.
    private func restartAlwaysOn() {
        guard mode == .alwaysOn else { return }
        letGo()
        touches.stop()
        mode = .off
        updateAlwaysOn()
    }

    private func pause(_ reason: Pause) {
        pauses.insert(reason)
        keys.endHold()
        updateAlwaysOn()
    }

    /// The trackpad needs a moment after waking before it reports touches again.
    private func resume(_ reason: Pause) {
        Task { [weak self] in
            try? await Task.sleep(for: Self.wakeDelay)
            self?.pauses.remove(reason)
            self?.updateAlwaysOn()
        }
    }

    // MARK: Touches

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func readTrackpad() -> Bool {
        do {
            try touches.start { [weak self] in self?.handle($0) }
        } catch {
            Log.input.error("Trackpad unavailable: \(String(describing: error), privacy: .public)")
            model.problem = .trackpadUnavailable
            return false
        }
        if model.problem == .trackpadUnavailable { model.problem = nil }
        return true
    }

    /// Ends whatever a finger is doing and frees the pointer.
    private func letGo() {
        endScrub(jumps: true)
        levelSlide = nil
        cancelNote?.cancel()
        model.slideCancel = nil
        machine.release()
        pointer.setTracking(false)
        restCheck?.invalidate()
        restCheck = nil
        hide?.cancel()
        hide = nil
        model.highlighted = nil
        model.slidingEdge = nil
        model.isPadVisible = false
        model.touch.settle()
    }

    private func showPad() {
        guard machine.isPadActive else { return }
        hide?.cancel()
        hide = nil
        if !model.isPadVisible {
            readLevels()
            if mode == .alwaysOn, model.layout.showsCopies { offerCopies() }
        }
        model.isPadVisible = true
    }

    /// An always-on pad shows what happened and then gets out of the way.
    private func hidePadSoon() {
        guard hide == nil else { return }
        hide = Task { [weak self] in
            try? await Task.sleep(for: Self.showTime)
            guard !Task.isCancelled, let self else { return }
            self.hide = nil
            self.model.isPadVisible = false
            self.model.highlighted = nil
        }
    }

    /// Reads the newest copies once for a hold, so no button changes under the finger.
    private func offerCopies() {
        guard let copies, model.layouts.contains(where: \.showsCopies) else { return }
        Task {
            let recent = await copies.recentCopies()
            model.copies = recent
            if mode == .hold { copies.offeredCopies = recent }
        }
    }

    /// False for a button without an action, or whose copy doesn't exist yet.
    private func canFire(_ zone: Zone) -> Bool {
        if case .pasteCopy(let number) = zone.action, mode == .hold, let copies = model.copies {
            return number <= copies.count
        }
        return zone.action != nil
    }

    private func readLevels() {
        // A whole grid shows no levels, but its slider alone does.
        guard model.layout.style == .controls || model.store.settings.look == .touched else { return }
        let sliders = Set(PadEdge.allCases.map(model.slider))
        for slider in sliders { model.levels[slider] = SystemLevels.read(slider) }
        if sliders.contains(.media), !isMovingMedia {
            Task {
                let time = await NowPlaying.read()
                if !isMovingMedia { model.media = time }
            }
        }
    }

    private func handle(_ frame: [Touch]) {
        lastFrame = now
        let event = machine.touches(frame, at: lastFrame)
        switch event {
        case .fired, .skipped: pointer.expectLateClick()
        default: if machine.state == .yielded { pointer.forgetLateClick() }
        }
        followTracking()
        switch event {
        case .entered(let zone):
            if mode == .hold { showPad() }
            let hasAction = canFire(model.layout.zones[zone])
            model.highlighted = hasAction ? zone : nil
            if hasAction { tick(.alignment) }
            // Always on can't know yet whether this finger wants the button or the pointer.
            if mode == .hold {
                hasAction ? model.touch.show(.button(model.layout.zones[zone])) : model.touch.hide()
            }
        case .fired(let zone):
            if mode == .alwaysOn {
                showPad()
                hidePadSoon()
            } else {
                model.highlighted = nil
            }
            let used = model.layout.zones[zone]
            if canFire(used) { model.touch.show(.button(used), isDone: true) }
            fire(used)
        case .swiped(let direction):
            guard let step = model.store.settings.swipe.step(for: direction),
                let target = model.store.configuration.layout(from: model.layout.id, step: step)
            else { return }
            show(target, step: step)
        case .slid(let edge, let steps):
            model.highlighted = nil
            model.slidingEdge = edge
            model.slideCancel = .offered
            model.touch.show(.slider(model.slider(on: edge)))
            // First, so that showing the pad doesn't read the media a second time.
            slide(model.slider(on: edge), steps: steps)
            showPad()
        case .leftSlider:
            tick(.alignment)
            model.slideCancel = .holding
        case .returnedToSlider:
            tick(.alignment)
            model.slideCancel = .offered
        case .cancelledSlide:
            cancelSlide()
        case .skipped(let edge, let forward):
            let seconds = Double(model.layout.controls.skip(on: edge))
            model.touch.show(.skip(seconds: Int(seconds), forward: forward), isDone: true)
            // Before showing the pad, for the same reason.
            skip(by: forward ? seconds : -seconds)
            showPad()
            if mode == .alwaysOn { hidePadSoon() }
        case nil:
            if !machine.isTracking { settle() }
        }
    }

    private func settle() {
        // A second finger gives the trackpad back, so it also cancels the jump.
        endScrub(jumps: machine.state != .yielded)
        levelSlide = nil
        if model.slideCancel != .done { model.slideCancel = nil }
        model.slidingEdge = nil
        model.touch.settle()
        if mode == .alwaysOn, model.isPadVisible {
            hidePadSoon()
        } else {
            model.highlighted = nil
        }
    }

    /// Holds the pointer while a finger is busy, and makes sure it is never held for longer.
    private func followTracking() {
        pointer.setTracking(machine.isTracking)
        guard machine.isTracking else {
            restCheck?.invalidate()
            restCheck = nil
            return
        }
        guard restCheck == nil else { return }
        let timer = Timer(timeInterval: Self.restCheckInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkRest() }
        }
        RunLoop.main.add(timer, forMode: .common)
        restCheck = timer
    }

    private func checkRest() {
        machine.expire(at: now)
        if mode == .alwaysOn, now - lastFrame > Self.silenceLimit { machine.forgetTouches() }
        followTracking()
        if !machine.isTracking { settle() }
    }

    private func show(_ layout: PadLayout, step: Int) {
        model.lastStep = step
        model.layoutID = layout.id
        lastUsedLayout = layout.id
        defaults.set(layout.id.uuidString, forKey: Self.lastLayoutKey)
        machine.setSurface(layout.surface)
        model.touch.show(.layout(layout), isDone: true)
        readLevels()
        showPad()
        tick(.levelChange)
    }

    private func fire(_ zone: Zone) {
        guard let action = zone.action, canFire(zone) else { return }
        if case .goToLayout(let id) = action {
            guard let index = model.store.configuration.index(of: id) else { return }
            if mode == .alwaysOn {
                jumpAlwaysOn(to: model.layouts[index])
                return
            }
            show(model.layouts[index], step: index < model.layoutIndex ? -1 : 1)
            return
        }
        let title = zone.title(in: model.layouts)
        onUse?(title)
        run([action], title: title)
    }

    /// Always on can only move to another control pad: a grid would leave no room for the normal trackpad.
    private func jumpAlwaysOn(to layout: PadLayout) {
        guard layout.style == .controls, let chosen = model.store.settings.alwaysOn else {
            NSSound.beep()
            return
        }
        jump = (chosen, layout.id)
        model.highlighted = nil
        updateAlwaysOn()
        model.touch.show(.layout(model.layout), isDone: true)
        readLevels()
    }

    private func slide(_ slider: EdgeSlider, steps: Int) {
        if slider == .media {
            moveScrub(by: steps)
            return
        }
        if levelSlide == nil {
            levelSlide = LevelSlide(slider: slider, restore: SystemLevels.restorer(slider))
        }
        levelSlide?.steps += steps
        tick(.alignment)
        press(slider, steps: steps)
    }

    private func press(_ slider: EdgeSlider, steps: Int) {
        guard steps != 0, let key = slider.key(up: steps > 0) else { return }
        run(Array(repeating: .media(key), count: abs(steps)), title: key.title)
        readLevelsSoon()
    }

    /// Puts everything back as it was before the slide, and says so in the middle of the pad.
    private func cancelSlide() {
        endScrub(jumps: false)
        if let levelSlide {
            if let restore = levelSlide.restore {
                restore()
                readLevelsSoon()
            } else {
                press(levelSlide.slider, steps: -levelSlide.steps)
            }
        }
        tick(.levelChange)
        model.slideCancel = .done
        cancelNote?.cancel()
        cancelNote = Task { [weak self] in
            try? await Task.sleep(for: Self.showTime)
            guard !Task.isCancelled, let self, self.model.slideCancel == .done else { return }
            self.model.slideCancel = nil
        }
        settle()
    }

    private func readLevelsSoon() {
        // macOS changes the level a moment after the key.
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            readLevels()
        }
    }

    private var isMovingMedia: Bool { scrub != nil || waitingSkips > 0 }

    private func skip(by seconds: Double) {
        tick(.alignment)
        waitingSkips += 1
        let previous = skips
        skips = Task {
            await previous?.value
            defer { waitingSkips -= 1 }
            var start: MediaTime?
            if let lastSkip, now - lastSkip.at < Self.skipMemory {
                start = lastSkip.end
            } else {
                start = await NowPlaying.read()
            }
            let end = start?.moved(seconds: seconds)
            if let end {
                NowPlaying.jump(to: end)
                lastSkip = (end, now)
            }
            if scrub == nil { model.media = end }
        }
    }

    private func moveScrub(by steps: Int) {
        if scrub == nil {
            tick(.alignment)
            let start = Task { await NowPlaying.read() }
            scrub = Scrub(start: start)
        }
        scrub?.steps += steps
        Task { await showScrub() }
    }

    private func showScrub() async {
        guard let start = scrub?.start else { return }
        let time = await start.value
        guard let scrub, scrub.start == start else { return }
        model.media = time?.moved(by: scrub.steps)
    }

    /// The jump waits for the finger to lift, so a video doesn't load every place on the way.
    private func endScrub(jumps: Bool) {
        guard let ended = scrub else { return }
        scrub = nil
        lastSkip = nil
        Task {
            guard let start = await ended.start.value else { return }
            let end = jumps ? start.moved(by: ended.steps) : start
            if jumps { NowPlaying.jump(to: end) }
            if scrub == nil { model.media = end }
        }
    }

    private func run(_ actions: [ZoneAction], title: String) {
        Task {
            do throws(ActionFailure) {
                for action in actions { try await runner.run(action) }
                model.problem = nil
            } catch {
                model.problem = .action(error, zone: title)
                NSSound.beep()
            }
        }
    }

    private func tick(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        guard model.store.settings.tapFeedback else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }

    private func pauseWithTheSession() {
        let workspace = NSWorkspace.shared.notificationCenter
        let session = DistributedNotificationCenter.default()
        let events: [(NotificationCenter, Notification.Name, Pause, isPause: Bool)] = [
            (workspace, NSWorkspace.willSleepNotification, .sleep, true),
            (workspace, NSWorkspace.screensDidSleepNotification, .sleep, true),
            (workspace, NSWorkspace.didWakeNotification, .sleep, false),
            (workspace, NSWorkspace.screensDidWakeNotification, .sleep, false),
            (workspace, NSWorkspace.sessionDidResignActiveNotification, .otherUser, true),
            (workspace, NSWorkspace.sessionDidBecomeActiveNotification, .otherUser, false),
            (session, Notification.Name("com.apple.screenIsLocked"), .lockScreen, true),
            (session, Notification.Name("com.apple.screenIsUnlocked"), .lockScreen, false),
        ]
        observers = events.map { center, name, reason, isPause in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { isPause ? self?.pause(reason) : self?.resume(reason) }
            }
        }
    }
}
