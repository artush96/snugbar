import AppKit
import SnugbarCore

@MainActor
protocol ActionRunning {
    func run(_ action: ZoneAction) async throws(ActionFailure)
}

/// The clipboard history, as far as buttons on the trackpad need it.
@MainActor
protocol CopyPasting: AnyObject {
    /// The newest copies. Nil while the history is off.
    func recentCopies() async -> [Clip]?
    /// What the pad shows while the key is held. Buttons paste exactly these, also when something new is copied.
    var offeredCopies: [Clip]? { get set }
    func pasteCopy(_ number: Int) async throws(ActionFailure)
    func openHistory()
    /// Pastes this one, or only copies it when Snugbar may not press keys.
    func use(_ clip: Clip) async
}

enum ActionFailure: Error, Equatable {
    case notFound
    case didNotOpen
    case eventNotCreated
    case shortcutFailed
    case toolOff
    /// Keep awake refused.
    case awake(AwakeStop)
    case micRefused
    /// macOS didn't let Show keys listen.
    case keysRefused
}

/// Runs every action except `goToLayout`, which belongs to `PadController`.
struct ActionRunner: ActionRunning {
    weak var copies: (any CopyPasting)?
    weak var tools: ToolHost?

    /// Gives an app that just opened a moment to come to the front before the next step.
    private static let stepPause = Duration.milliseconds(200)

    func run(_ action: ZoneAction) async throws(ActionFailure) {
        switch action {
        case .openApp(let bundleID, _):
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                throw .notFound
            }
            try await openApp(url)
        case .openFile(let path):
            guard FileManager.default.fileExists(atPath: path) else { throw .notFound }
            guard NSWorkspace.shared.open(URL(filePath: path)) else { throw .didNotOpen }
        case .openLink(let url):
            guard WebLink.isAllowed(url), NSWorkspace.shared.open(url) else { throw .didNotOpen }
        case .shortcut(let shortcut): try press(shortcut)
        case .media(let key): try press(key)
        case .system(let action):
            let url = URL(filePath: "/System/Applications/Mission Control.app")
            try await openApp(url, arguments: action.arguments)
        case .runShortcut(let id, _): try await ShortcutsCatalog.run(id)
        case .sequence(let steps):
            for (index, step) in steps.enumerated() {
                if index > 0 { try? await Task.sleep(for: Self.stepPause) }
                try await run(step)
            }
        case .openClipboard: copies?.openHistory()
        case .pasteCopy(let number): try await copies?.pasteCopy(number)
        case .tool(let action): try tools?.run(action)
        case .goToLayout: assertionFailure("PadController handles layout changes")
        }
    }

    private func openApp(_ url: URL, arguments: [String] = []) async throws(ActionFailure) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.arguments = arguments
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        } catch {
            Log.actions.error("Could not open an app: \(error.localizedDescription, privacy: .private)")
            throw .didNotOpen
        }
    }

    private func press(_ shortcut: Shortcut) throws(ActionFailure) {
        // A private source, so the key being held is not mixed into the shortcut.
        let source = CGEventSource(stateID: .privateState)
        for isDown in [true, false] {
            guard
                let event = CGEvent(
                    keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: isDown)
            else { throw .eventNotCreated }
            event.flags = CGEventFlags(shortcut.modifiers)
            event.setIntegerValueField(.eventSourceUserData, value: HoldKeyMonitor.ownEventMark)
            event.post(tap: .cghidEventTap)
        }
    }

    private func press(_ key: MediaKey) throws(ActionFailure) {
        for isDown in [true, false] {
            guard
                let event = NSEvent.otherEvent(
                    with: .systemDefined, location: .zero,
                    modifierFlags: .init(rawValue: isDown ? 0xA00 : 0xB00),
                    timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                    data1: key.eventData(isDown: isDown), data2: -1)?.cgEvent
            else { throw .eventNotCreated }
            event.post(tap: .cghidEventTap)
        }
    }
}

extension SystemAction {
    /// What Mission Control's own app understands.
    var arguments: [String] {
        switch self {
        case .missionControl: []
        case .showDesktop: ["1"]
        case .appWindows: ["2"]
        }
    }
}

extension MediaKey {
    /// NX_KEYTYPE_* values from ev_keymap.h.
    var systemCode: Int {
        switch self {
        case .volumeUp: 0
        case .volumeDown: 1
        case .brightnessUp: 2
        case .brightnessDown: 3
        case .mute: 7
        case .playPause: 16
        case .next: 17
        case .previous: 18
        case .keyboardUp: 21
        case .keyboardDown: 22
        }
    }

    func eventData(isDown: Bool) -> Int {
        (systemCode << 16) | ((isDown ? 0xA : 0xB) << 8)
    }
}

extension CGEventFlags {
    init(_ modifiers: Shortcut.Modifiers) {
        self = []
        if modifiers.contains(.command) { insert(.maskCommand) }
        if modifiers.contains(.shift) { insert(.maskShift) }
        if modifiers.contains(.option) { insert(.maskAlternate) }
        if modifiers.contains(.control) { insert(.maskControl) }
    }
}
