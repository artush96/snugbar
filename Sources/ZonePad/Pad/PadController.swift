import AppKit
import ZonePadCore

/// Connects the key, the trackpad, the pointer and the actions. The rules live in `PadMachine`.
@MainActor
final class PadController {
    /// Quick shortcuts such as Right Command-C finish before this, so the pad doesn't flash.
    private static let revealDelay = Duration.milliseconds(140)
    private static let enabledKey = "isEnabled"

    let model: PadModel

    private let touches = TouchReader()
    private let keys = HoldKeyMonitor()
    private let pointer = PointerGuard()
    private let runner: any ActionRunning
    private let defaults: UserDefaults
    private var machine: PadMachine
    private var reveal: Task<Void, Never>?
    private var observers: [any NSObjectProtocol] = []

    init(model: PadModel, runner: any ActionRunning, defaults: UserDefaults = .standard) {
        self.model = model
        self.runner = runner
        self.defaults = defaults
        machine = PadMachine(grid: model.layout.grid)
        model.isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        keys.onSignal = { [weak self] in self?.handle($0) }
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

    private func handle(_ signal: HoldKeyMonitor.Signal) {
        switch signal {
        case .pressed: beginHold()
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
            model.highlighted = zone
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        case .fired(let zone):
            model.highlighted = nil
            fire(model.layout.zones[zone])
        case nil:
            if !machine.isTracking { model.highlighted = nil }
        }
    }

    private func fire(_ zone: Zone) {
        Task {
            do throws(ActionFailure) {
                try await runner.run(zone.action)
                model.problem = nil
            } catch {
                model.problem = .action(error, zone: zone.name)
                NSSound.beep()
            }
        }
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
