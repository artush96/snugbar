import AppKit
import ZonePadCore

/// Connects the key, the trackpad, the pointer and the actions. The rules live in `PadMachine`.
@MainActor
final class PadController {
    /// Quick shortcuts such as Right Command-C finish before this, so the pad doesn't flash.
    private static let revealDelay = Duration.milliseconds(140)
    private static let enabledKey = "isEnabled"
    private static let lastLayoutKey = "lastLayout"

    let model: PadModel

    private let touches = TouchReader()
    private let keys = HoldKeyMonitor()
    private let pointer = PointerGuard()
    private let runner: any ActionRunning
    private let defaults: UserDefaults
    private var lastUsedLayout: UUID?
    private var machine = PadMachine(shape: PadShape(grid: .large))
    private var reveal: Task<Void, Never>?
    private var observers: [any NSObjectProtocol] = []

    /// True while the settings window records a shortcut, so the hold key can be part of it.
    var isSuspended = false {
        didSet { if isSuspended { keys.endHold() } }
    }

    init(model: PadModel, runner: any ActionRunning, defaults: UserDefaults = .standard) {
        self.model = model
        self.runner = runner
        self.defaults = defaults
        model.isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        lastUsedLayout = defaults.string(forKey: Self.lastLayoutKey).flatMap(UUID.init)
        model.layoutID = model.store.configuration.startLayout(forApp: nil, lastUsed: lastUsedLayout).id
        keys.onSignal = { [weak self] in self?.handle($0) }
        followSettings()
        endHoldWhenSessionPauses()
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
        keys.start()
    }

    func stop() {
        keys.stop()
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
        machine.edges = Set(PadEdge.allCases.filter { settings.slider(on: $0) != .off })
    }

    private func handle(_ signal: HoldKeyMonitor.Signal) {
        switch signal {
        case .pressed:
            if !isSuspended { beginHold() }
        case .released:
            machine.release()
            endHold()
        case .interrupted:
            machine.otherKey()
            endHold()
        }
    }

    private func beginHold() {
        do {
            try touches.start { [weak self] in self?.handle($0) }
        } catch {
            Log.input.error("Trackpad unavailable: \(String(describing: error), privacy: .public)")
            model.problem = .trackpadUnavailable
            return
        }
        model.problem = nil
        let frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        model.layoutID = model.store.configuration.startLayout(forApp: frontApp, lastUsed: lastUsedLayout).id
        machine.setShape(model.layout.shape)
        machine.press()
        pointer.begin()
        reveal = Task { [weak self] in
            try? await Task.sleep(for: Self.revealDelay)
            guard !Task.isCancelled else { return }
            self?.showPad()
        }
    }

    private func endHold() {
        reveal?.cancel()
        reveal = nil
        touches.stop()
        pointer.end()
        model.highlighted = nil
        model.slidingEdge = nil
        model.isPadVisible = false
    }

    private func showPad() {
        guard machine.isPadActive else { return }
        model.isPadVisible = true
    }

    private func handle(_ frame: [Touch]) {
        let event = machine.touches(frame)
        pointer.setTracking(machine.isTracking)
        switch event {
        case .entered(let zone):
            showPad()
            let hasAction = model.layout.zones[zone].action != nil
            model.highlighted = hasAction ? zone : nil
            if hasAction { tick(.alignment) }
        case .fired(let zone):
            model.highlighted = nil
            fire(model.layout.zones[zone])
        case .swiped(let direction):
            guard let step = model.store.settings.swipe.step(for: direction),
                let target = model.store.configuration.layout(from: model.layout.id, step: step)
            else { return }
            show(target, step: step)
        case .slid(let edge, let steps):
            model.highlighted = nil
            model.slidingEdge = edge
            showPad()
            slide(model.store.settings.slider(on: edge), steps: steps)
        case nil:
            if !machine.isTracking {
                model.highlighted = nil
                model.slidingEdge = nil
            }
        }
    }

    private func show(_ layout: PadLayout, step: Int) {
        model.lastStep = step
        model.layoutID = layout.id
        lastUsedLayout = layout.id
        defaults.set(layout.id.uuidString, forKey: Self.lastLayoutKey)
        machine.setShape(layout.shape)
        showPad()
        tick(.levelChange)
    }

    private func fire(_ zone: Zone) {
        guard let action = zone.action else { return }
        if case .goToLayout(let id) = action {
            guard let index = model.store.configuration.index(of: id) else { return }
            show(model.layouts[index], step: index < model.layoutIndex ? -1 : 1)
            return
        }
        run([action], title: zone.title(in: model.layouts))
    }

    private func slide(_ slider: EdgeSlider, steps: Int) {
        guard let key = slider.key(up: steps > 0) else { return }
        tick(.alignment)
        run(Array(repeating: .media(key), count: abs(steps)), title: key.title)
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

    private func endHoldWhenSessionPauses() {
        let center = NSWorkspace.shared.notificationCenter
        let names = [
            NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ]
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.keys.endHold() }
            }
        }
    }
}
