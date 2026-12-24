import AppKit
import ZonePadCore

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

    private let model: PadModel
    private let history: HistoryController
    private let actions: Actions
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    init(model: PadModel, history: HistoryController, actions: Actions) {
        self.model = model
        self.history = history
        self.actions = actions
        super.init()
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseUp])
        item.button?.toolTip = Strings.appName
        follow()
    }

    private func follow() {
        withObservationTracking {
            let symbol = Self.symbol(for: model, isPaused: history.model.isPaused)
            let label = history.model.isPaused ? Strings.historyPaused : nil
            item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: Strings.appName)
            item.button?.setAccessibilityLabel(
                [Strings.appName, label].compactMap(\.self).joined(separator: ", "))
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
    }

    static func symbol(for model: PadModel, isPaused: Bool) -> String {
        if model.isEnabled, model.problem?.stopsThePad == true { return "exclamationmark.triangle" }
        if isPaused { return "pause.rectangle" }
        return model.isPadVisible ? "rectangle.grid.3x2.fill" : "rectangle.grid.3x2"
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
        menu.addItem(.separator())
        menu.addItem(ActionItem(Strings.settingsMenu, key: ",", actions.openSettings))
        menu.addItem(ActionItem(Strings.quit, key: "q") { NSApplication.shared.terminate(nil) })
        return menu
    }

    private var statusText: String {
        guard model.isEnabled else { return Strings.padOff }
        return model.problem.map(Strings.problem)
            ?? (model.isAlwaysOn
                ? Strings.alwaysOnNow(model.layout.name)
                : Strings.ready(model.store.settings.holdKey.title.lowercased()))
    }
}

/// A menu item that runs a closure.
private final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, key: String = "", isOn: Bool = false, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(runAction), keyEquivalent: key)
        target = self
        state = isOn ? .on : .off
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("Not used") }

    @objc private func runAction() { run() }
}

extension PadModel.Problem {
    /// Everything but a single action that failed.
    var stopsThePad: Bool {
        if case .action = self { return false }
        return true
    }
}
