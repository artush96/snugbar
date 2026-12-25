import AppKit
import SnugbarCore

/// Menu bar icons of single tools, beside the one of Snugbar. The one of Mic mute is there only while muted.
@MainActor
final class ToolIcons {
    private let store: ConfigStore
    private let tools: ToolHost
    private let openPage: (ToolID) -> Void
    private var icons: [ToolID: ToolIcon] = [:]
    private var isStopped = false

    init(store: ConfigStore, tools: ToolHost, openPage: @escaping (ToolID) -> Void) {
        self.store = store
        self.tools = tools
        self.openPage = openPage
        follow()
    }

    func stop() {
        isStopped = true
        for icon in icons.values { icon.remove() }
        icons = [:]
    }

    /// The tools with an icon now, and what it looks like.
    static func shown(_ settings: AppSettings, _ tools: ToolHost) -> [ToolID: String] {
        var shown: [ToolID: String] = [:]
        for id in ToolID.withOwnIcon where settings.ownIcons.contains(id) && tools.tools[id] != nil {
            let symbol = SettingsPane(id).symbol
            let isActive =
                switch id {
                case .keepAwake: tools.awake?.isAwake == true
                case .mirror: tools.mirror?.isOpen == true
                case .watch: tools.watch?.current.isEmpty == false
                case .keys: tools.keys?.isActive == true
                default: false
                }
            shown[id] = isActive ? symbol + ".fill" : symbol
        }
        if settings.mic.showsSign, tools.micMute?.isMuted == true { shown[.micMute] = "mic.slash.fill" }
        return shown
    }

    private func follow() {
        guard !isStopped else { return }
        let shown = withObservationTracking {
            Self.shown(store.settings, tools)
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
        for id in icons.keys where shown[id] == nil { icons.removeValue(forKey: id)?.remove() }
        for (id, symbol) in shown {
            let icon = icons[id] ?? ToolIcon(id, click: { [weak self] in self?.click(id, $0) })
            icons[id] = icon
            icon.set(symbol)
        }
    }

    private func click(_ id: ToolID, _ icon: ToolIcon) {
        if icon.wantsMenu { return icon.open(menu(for: id)) }
        switch id {
        case .micMute: tools.micMute?.toggle()
        case .mirror: tools.mirror?.toggle()
        case .keys: tools.keys?.toggle()
        case .keepAwake: icon.open(menu(for: id))
        case .watch, .uninstaller, .cleaner, .background, .archives, .rules, .torrents: tools.openWindow?(id)
        case .mouse, .stats, .notch, .dock: openPage(id)
        }
    }

    private func menu(for id: ToolID) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for item in ToolMenu.items(for: id, tools) { menu.addItem(item) }
        if id == .keepAwake, let list = menu.items.first?.submenu {
            // Without a step in between: the icon already says which tool this is.
            menu.removeAllItems()
            for item in list.items {
                list.removeItem(item)
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        menu.addItem(
            ActionItem(Strings.settings(of: SettingsPane(id).title) + "…") { [openPage] in openPage(id) })
        return menu
    }
}

/// One of them.
@MainActor
final class ToolIcon: NSObject {
    private static let menuGap: CGFloat = 6

    private let id: ToolID
    private let click: (ToolIcon) -> Void
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    init(_ id: ToolID, click: @escaping (ToolIcon) -> Void) {
        self.id = id
        self.click = click
        super.init()
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.toolTip = id == .micMute ? Strings.micMuted : SettingsPane(id).title
        item.button?.setAccessibilityLabel(item.button?.toolTip)
    }

    func set(_ symbol: String) {
        // Not every symbol has a filled form.
        let plain = symbol.replacingOccurrences(of: ".fill", with: "")
        item.button?.image =
            NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: plain, accessibilityDescription: nil)
    }

    func remove() { NSStatusBar.system.removeStatusItem(item) }

    var wantsMenu: Bool {
        let event = NSApplication.shared.currentEvent
        return event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
    }

    func open(_ menu: NSMenu) {
        guard let button = item.button else { return }
        let below = button.isFlipped ? button.bounds.maxY + Self.menuGap : -Self.menuGap
        button.highlight(true)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: below), in: button)
        button.highlight(false)
    }

    @objc private func clicked() { click(self) }
}

/// The lines of each tool, for the menu of Snugbar or of the tool's own icon.
@MainActor
enum ToolMenu {
    static func items(for id: ToolID, _ tools: ToolHost) -> [NSMenuItem] {
        guard tools.tools[id] != nil else { return [] }
        switch id {
        case .keepAwake: return tools.awake.map { [awake($0)] } ?? []
        case .micMute:
            guard let mic = tools.micMute else { return [] }
            return [ActionItem(Strings.micMute, isOn: mic.isMuted) { mic.toggle() }]
        case .mirror:
            guard let mirror = tools.mirror else { return [] }
            return [ActionItem(Strings.mirror, isOn: mirror.isOpen) { mirror.toggle() }]
        case .keys:
            guard let keys = tools.keys else { return [] }
            var items: [NSMenuItem] = [ActionItem(Strings.showKeys, isOn: keys.isShowing) { keys.toggle() }]
            if keys.isRecording {
                items.append(ActionItem(Strings.keysStopRecording) { keys.stopRecording() })
            }
            return items
        case .watch:
            guard let watch = tools.watch else { return [] }
            let lines = watch.current.map { use in
                let line = NSMenuItem(title: Strings.uses(use.user), action: nil, keyEquivalent: "")
                line.isEnabled = false
                return line
            }
            return lines + [ActionItem(Strings.watchHistory + "…") { tools.openWindow?(id) }]
        case .uninstaller, .cleaner, .background, .archives, .rules, .torrents:
            return [ActionItem(SettingsPane(id).title + "…") { tools.openWindow?(id) }]
        case .mouse, .stats, .notch, .dock: return []
        }
    }

    private static func awake(_ awake: KeepAwake) -> NSMenuItem {
        let item = NSMenuItem(
            title: awake.isAwake ? Strings.awake(awake) : Strings.keepAwake, action: nil,
            keyEquivalent: "")
        let menu = NSMenu()
        menu.autoenablesItems = false
        if awake.isAwake {
            menu.addItem(ActionItem(Strings.awakeTurnOff) { awake.turnOff() })
            if awake.end != nil {
                for length in AwakeLength.extensions {
                    menu.addItem(
                        ActionItem(Strings.longer(length)) { awake.extend(by: length.seconds ?? 0) })
                }
            }
            menu.addItem(.separator())
        } else if let stopped = awake.stopped, stopped != .done {
            let reason = NSMenuItem(title: Strings.awakeStopped(stopped), action: nil, keyEquivalent: "")
            reason.isEnabled = false
            menu.addItem(reason)
            menu.addItem(.separator())
        }
        for length in AwakeLength.allCases {
            menu.addItem(ActionItem(length.title) { awake.turnOn(for: length) })
        }
        menu.addItem(.separator())
        let apps = NSMenuItem(title: Strings.awakeWhileOpen, action: nil, keyEquivalent: "")
        apps.submenu = openApps { awake.turnOn(whileOpen: $0) }
        menu.addItem(apps)
        menu.addItem(ActionItem(Strings.awakeUntilDownloaded + "…") { AwakeDownload.choose(for: awake) })
        item.submenu = menu
        return item
    }

    /// The apps with an icon in the Dock.
    private static func openApps(_ choose: @escaping (LinkedApp) -> Void) -> NSMenu {
        let menu = NSMenu()
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> LinkedApp? in
                guard let id = app.bundleIdentifier, let name = app.localizedName else { return nil }
                return LinkedApp(bundleID: id, name: name)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        for app in apps {
            let item = ActionItem(app.name) { choose(app) }
            let icon = AppIcons.icon(bundleID: app.bundleID)?.copy() as? NSImage
            icon?.size = NSSize(width: Theme.Size.menuIcon, height: Theme.Size.menuIcon)
            item.image = icon
            menu.addItem(item)
        }
        return menu
    }
}
