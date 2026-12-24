import AppKit
import SnugbarCore

/// The menu bar icon. A click opens the clipboard history, a two-finger tap or right click opens the menu.
@MainActor
final class StatusItem: NSObject {
    struct Actions {
        let setPadEnabled: (Bool) -> Void
        let allowAccess: () -> Void
        let retry: () -> Void
        let openSettings: () -> Void
    }

    private static let menuGap: CGFloat = 6
    private static let signSize: CGFloat = 5
    /// Between the sign and the icon.
    private static let signGap: CGFloat = 1.5

    private let model: PadModel
    private let history: HistoryController
    private let tools: ToolHost
    private let actions: Actions
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    init(model: PadModel, history: HistoryController, tools: ToolHost, actions: Actions) {
        self.model = model
        self.history = history
        self.tools = tools
        self.actions = actions
        super.init()
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseUp])
        follow()
    }

    private func follow() {
        withObservationTracking {
            let isMuted = tools.micMute?.isMuted == true
            let symbol = Self.symbol(
                for: model, isPaused: history.model.isPaused,
                isMuted: isMuted && model.store.settings.mic.showsSign)
            let paused = history.model.isPaused ? Strings.historyPaused : nil
            let awake = tools.awake.flatMap { $0.isAwake ? Strings.awake(until: $0.end) : nil }
            let keys = tools.keys.flatMap { keys in
                keys.isRecording ? Strings.keysRecording : keys.isShowing ? Strings.keysShowing : nil
            }
            item.button?.image =
                keys != nil
                ? Self.redImage
                : Self.image(symbol, hasSign: awake != nil && model.store.settings.awake.showsSign)
            let muted = isMuted ? Strings.micMuted : nil
            let facts = [keys, muted, awake].compactMap(\.self)
            item.button?.toolTip = facts.isEmpty ? Strings.appName : facts.joined(separator: ", ")
            item.button?.setAccessibilityLabel(
                ([Strings.appName] + [paused].compactMap(\.self) + facts).joined(separator: ", "))
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
    }

    /// While keys are read. It can't be turned off.
    static var redImage: NSImage? {
        let icon = NSImage(systemSymbolName: "record.circle.fill", accessibilityDescription: Strings.appName)?
            .withSymbolConfiguration(.init(paletteColors: [.white, .systemRed]))
        icon?.isTemplate = false
        return icon
    }

    /// - Parameter hasSign: adds a dot at the lower right.
    static func image(_ symbol: String, hasSign: Bool) -> NSImage? {
        let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: Strings.appName)
        guard hasSign, let icon else { return icon }
        let image = NSImage(size: icon.size, flipped: false) { area in
            icon.draw(in: area)
            let dot = NSRect(x: area.maxX - signSize, y: area.minY, width: signSize, height: signSize)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dot.insetBy(dx: -signGap, dy: -signGap)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = Strings.appName
        return image
    }

    static func symbol(for model: PadModel, isPaused: Bool, isMuted: Bool = false) -> String {
        if model.isEnabled, model.problem?.stopsThePad == true { return "exclamationmark.triangle" }
        if isMuted { return "mic.slash.fill" }
        if isPaused { return "pause.rectangle" }
        let symbol = model.store.settings.menuIcon.symbol
        return model.isPadVisible ? symbol + ".fill" : symbol
    }

    @objc private func clicked() {
        let event = NSApplication.shared.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            let frame = item.button.flatMap { button in
                button.window?.convertToScreen(button.convert(button.bounds, to: nil))
            }
            history.toggle(below: frame)
        }
    }

    private func showMenu() {
        history.close()
        guard let button = item.button else { return }
        let below = button.isFlipped ? button.bounds.maxY + Self.menuGap : -Self.menuGap
        button.highlight(true)
        makeMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: below), in: button)
        button.highlight(false)
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let status = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        if model.isEnabled {
            switch model.problem {
            case .needsPermission: menu.addItem(ActionItem(Strings.allowAccess + "…", actions.allowAccess))
            case .pointerGuardUnavailable, .trackpadUnavailable:
                menu.addItem(ActionItem(Strings.tryAgain, actions.retry))
            case .action, nil: break
            }
        }
        menu.addItem(.separator())
        let clipboard = model.store.settings.clipboard
        if clipboard.isOn {
            menu.addItem(
                ActionItem(clipboard.isPaused ? Strings.historyResume : Strings.historyPause) { [history] in
                    history.setPaused(!clipboard.isPaused)
                })
            if !clipboard.isPaused {
                menu.addItem(
                    ActionItem(Strings.historySkipNext, isOn: history.skipsNext) { [history] in
                        history.skipsNext.toggle()
                    })
            }
        }
        menu.addItem(
            ActionItem(Strings.trackpadPad, isOn: model.isEnabled) { [model, actions] in
                actions.setPadEnabled(!model.isEnabled)
            })
        if let awake = tools.awake { menu.addItem(awakeItem(awake)) }
        if let mic = tools.micMute {
            menu.addItem(ActionItem(Strings.micMute, isOn: mic.isMuted) { mic.toggle() })
        }
        if let mirror = tools.mirror {
            menu.addItem(ActionItem(Strings.mirror, isOn: mirror.isOpen) { mirror.toggle() })
        }
        if let keys = tools.keys {
            menu.addItem(ActionItem(Strings.showKeys, isOn: keys.isShowing) { keys.toggle() })
            if keys.isRecording {
                menu.addItem(ActionItem(Strings.keysStopRecording) { keys.stopRecording() })
            }
        }
        for use in tools.watch?.current ?? [] {
            let line = NSMenuItem(title: Strings.uses(use.user), action: nil, keyEquivalent: "")
            line.isEnabled = false
            menu.addItem(line)
        }
        menu.addItem(.separator())
        menu.addItem(ActionItem(Strings.settingsMenu, key: ",", actions.openSettings))
        menu.addItem(ActionItem(Strings.quit, key: "q") { NSApplication.shared.terminate(nil) })
        return menu
    }

    private func awakeItem(_ awake: KeepAwake) -> NSMenuItem {
        let item = NSMenuItem(
            title: awake.isAwake ? Strings.awake(until: awake.end) : Strings.keepAwake, action: nil,
            keyEquivalent: "")
        let menu = NSMenu()
        menu.autoenablesItems = false
        if awake.isAwake {
            menu.addItem(ActionItem(Strings.awakeTurnOff) { awake.turnOff() })
            menu.addItem(.separator())
        } else if let stopped = awake.stopped, stopped != .time {
            let reason = NSMenuItem(title: Strings.awakeStopped(stopped), action: nil, keyEquivalent: "")
            reason.isEnabled = false
            menu.addItem(reason)
            menu.addItem(.separator())
        }
        for length in AwakeLength.allCases {
            menu.addItem(ActionItem(length.title) { awake.turnOn(for: length) })
        }
        item.submenu = menu
        return item
    }

    private var statusText: String {
        guard model.isEnabled else { return Strings.padOff }
        return model.problem.map(Strings.problem)
            ?? (model.isAlwaysOn
                ? Strings.alwaysOnNow(model.layout.name)
                : Strings.ready(model.store.settings.holdKey.title.lowercased()))
    }
}

extension MenuIcon {
    /// Each also exists with ".fill", for when the pad is on screen.
    var symbol: String {
        switch self {
        case .grid: "rectangle.grid.3x2"
        case .touch: "hand.tap"
        case .clipboard: "list.clipboard"
        case .squares: "square.grid.2x2"
        case .command: "command.square"
        }
    }
}

extension PadModel.Problem {
    /// Everything but a single action that failed.
    var stopsThePad: Bool {
        if case .action = self { return false }
        return true
    }
}
