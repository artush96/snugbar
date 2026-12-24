import AppKit
import Carbon.HIToolbox
import Observation
import SnugbarCore

/// Gives a mouse its own scroll direction and uses for its extra buttons. The trackpad stays as it is.
@MainActor
@Observable
final class Mouse: Tool {
    enum State: Equatable { case noMouse, working, refused }

    private(set) var state = State.noMouse

    @ObservationIgnored private let settings: ConfigStore
    @ObservationIgnored private let devices: any MouseFinding
    @ObservationIgnored private let tap: any MouseTapping
    @ObservationIgnored private let runner: any ActionRunning
    @ObservationIgnored private var buttons = MouseButtons()
    @ObservationIgnored private var listener: (any NSObjectProtocol)?
    @ObservationIgnored var isSuspended = false
    /// The app in front, only to compare it with the list of exceptions.
    @ObservationIgnored var frontApp: String?

    init(
        settings: ConfigStore, devices: any MouseFinding = MouseDevices(), tap: any MouseTapping = MouseTap(),
        runner: any ActionRunning = ActionRunner()
    ) {
        self.settings = settings
        self.devices = devices
        self.tap = tap
        self.runner = runner
        frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        listener = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let id = app?.bundleIdentifier
            MainActor.assumeIsolated { self?.frontApp = id }
        }
        devices.listen { [weak self] in self?.follow() }
    }

    private var options: MouseSettings { settings.settings.mouse }

    func run(_ action: ToolAction) throws(ActionFailure) {}

    /// Also tries again after the user gave the permission.
    func settingsChanged() { follow() }

    func stop() {
        devices.stop()
        tap.stop()
        if let listener { NSWorkspace.shared.notificationCenter.removeObserver(listener) }
        listener = nil
        state = .noMouse
    }

    /// The tap exists only while a mouse is connected.
    private func follow() {
        guard devices.isConnected else {
            if state == .working { tap.stop() }
            buttons = MouseButtons()
            state = .noMouse
            return
        }
        guard state != .working else { return }
        state = tap.start { [weak self] in self?.decide($0) ?? .pass } ? .working : .refused
    }

    private func decide(_ event: MouseEvent) -> MouseDecision {
        let isLeftAlone = options.excludedApps.contains { $0.bundleID == frontApp }
        switch event {
        case .disabled:
            Log.input.notice("Mouse tap was disabled by macOS")
            // A release may have been missed.
            buttons = MouseButtons()
            return .pass
        case .wheel(let down, let sideways):
            guard !isLeftAlone else { return .pass }
            let next = (
                WheelRules.change(down, isSideways: false, settings: options),
                WheelRules.change(sideways, isSideways: true, settings: options)
            )
            return next == (down, sideways) ? .pass : .scroll(down: next.0, sideways: next.1)
        case .down(let button):
            switch buttons.down(button, use: isLeftAlone ? .asMac : options.use(of: button)) {
            case .run(let use):
                // Later, so this answer isn't held up.
                Task { [runner] in try? await runner.run(use.action) }
                return .swallow
            case .swallow: return .swallow
            case .pass: return .pass
            }
        case .dragged(let button): return buttons.dragged(button) == .swallow ? .swallow : .pass
        case .up(let button): return buttons.up(button) == .swallow ? .swallow : .pass
        case .other: return .pass
        }
    }
}

extension MouseButtonUse {
    /// Back and forward are ⌘[ and ⌘], which browsers and the Finder share.
    @MainActor var action: ZoneAction {
        func press(_ character: String, _ usual: Int) -> ZoneAction {
            .shortcut(
                Shortcut(keyCode: KeyNames.keyCode(for: character) ?? UInt16(usual), modifiers: .command))
        }
        return switch self {
        case .asMac: .sequence([])
        case .back: press("[", kVK_ANSI_LeftBracket)
        case .forward: press("]", kVK_ANSI_RightBracket)
        case .missionControl: .system(.missionControl)
        case .appWindows: .system(.appWindows)
        case .showDesktop: .system(.showDesktop)
        }
    }
}
