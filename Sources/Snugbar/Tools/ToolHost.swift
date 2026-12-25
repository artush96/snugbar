import Observation
import SnugbarCore

/// A part of the app with its own switch. It is created when the switch goes on, and released when it goes off.
@MainActor
protocol Tool: AnyObject {
    /// True while the user records a shortcut, which must not run anything then.
    var isSuspended: Bool { get set }
    /// Also called once after creation.
    func settingsChanged()
    /// Gives back everything: timers, listeners, shortcuts, windows. The tool is not used again.
    func stop()
    /// Instead of `stop` when a new version takes over at once. What the user started goes on there.
    func handOver(to next: inout Handover)
    /// Called after `stop` when the user turned the switch off, and not when Snugbar quits.
    func forget()
    func run(_ action: ToolAction) throws(ActionFailure)
}

extension Tool {
    func handOver(to next: inout Handover) { stop() }
    func forget() {}
}

/// Keeps exactly the tools whose switch is on.
@MainActor
@Observable
final class ToolHost {
    private(set) var tools: [ToolID: any Tool] = [:]
    @ObservationIgnored private let settings: ConfigStore
    @ObservationIgnored private let make: (@MainActor (ToolID, ConfigStore) -> any Tool)?
    @ObservationIgnored private var isRunning = false
    /// From the version before an update. Used once.
    @ObservationIgnored private var received: Handover?
    @ObservationIgnored private let message = MessagePanel()
    /// Shows the window of a tool.
    @ObservationIgnored var openWindow: ((ToolID) -> Void)?
    /// Shows the settings page of a tool.
    @ObservationIgnored var openPage: ((ToolID) -> Void)?
    /// The clipboard history, for the notch.
    @ObservationIgnored weak var copies: (any CopyPasting)?
    @ObservationIgnored var closeWindow: ((ToolID) -> Void)?

    @ObservationIgnored var isSuspended = false {
        didSet { for tool in tools.values { tool.isSuspended = isSuspended } }
    }

    /// - Parameter make: tests replace the tools.
    init(settings: ConfigStore, make: (@MainActor (ToolID, ConfigStore) -> any Tool)? = nil) {
        self.settings = settings
        self.make = make
    }

    private func create(_ id: ToolID) -> any Tool {
        if let make { return make(id, settings) }
        return switch id {
        case .keepAwake: KeepAwake(settings: settings)
        case .micMute: MicMute(settings: settings, staysMuted: received?.isMuted == true)
        case .watch:
            DeviceWatch(settings: settings, isOwnCamera: { [weak self] in self?.mirror?.isOpen == true })
        case .mirror: Mirror(settings: settings)
        case .mouse: Mouse(settings: settings)
        case .keys: ShowKeys(settings: settings)
        case .uninstaller:
            Uninstaller(
                settings: settings, openWindow: { [weak self] in self?.openWindow?(.uninstaller) },
                closeWindow: { [weak self] in self?.closeWindow?(.uninstaller) })
        case .cleaner: Cleaner(settings: settings, openWindow: { [weak self] in self?.openWindow?(.cleaner) })
        case .stats: Stats(settings: settings)
        case .background:
            BackgroundItems(settings: settings, openWindow: { [weak self] in self?.openWindow?(.background) })
        case .archives:
            Archives(settings: settings, openWindow: { [weak self] in self?.openWindow?(.archives) })
        case .rules:
            FolderRules(settings: settings, openWindow: { [weak self] in self?.openWindow?(.rules) })
        case .torrents:
            Torrents(
                settings: settings, tell: { [message] in message.show($0, symbol: "checkmark", seconds: 3) },
                openWindow: { [weak self] in self?.openWindow?(.torrents) })
        case .notch: Notch(settings: settings, tools: self)
        case .dock: Dock(settings: settings, tools: self)
        }
    }

    var awake: KeepAwake? { tools[.keepAwake] as? KeepAwake }
    var micMute: MicMute? { tools[.micMute] as? MicMute }
    var watch: DeviceWatch? { tools[.watch] as? DeviceWatch }
    var mirror: Mirror? { tools[.mirror] as? Mirror }
    var mouse: Mouse? { tools[.mouse] as? Mouse }
    var keys: ShowKeys? { tools[.keys] as? ShowKeys }
    var uninstaller: Uninstaller? { tools[.uninstaller] as? Uninstaller }
    var cleaner: Cleaner? { tools[.cleaner] as? Cleaner }
    var stats: Stats? { tools[.stats] as? Stats }
    var background: BackgroundItems? { tools[.background] as? BackgroundItems }
    var archives: Archives? { tools[.archives] as? Archives }
    var rules: FolderRules? { tools[.rules] as? FolderRules }
    var torrents: Torrents? { tools[.torrents] as? Torrents }
    var notch: Notch? { tools[.notch] as? Notch }
    var dock: Dock? { tools[.dock] as? Dock }

    /// Again after the permission was given, so a tool that needs it can go on.
    /// - Parameter received: what was going on when the old version made room.
    func start(with received: Handover? = nil) {
        guard !isRunning else {
            for tool in tools.values { tool.settingsChanged() }
            return
        }
        isRunning = true
        self.received = received
        follow()
        self.received = nil
        guard let received else {
            awake?.startAtLaunch()
            return
        }
        awake?.goOn(received)
        if let timer = received.dockTimer { dock?.goOn(with: timer) }
        if let timer = received.notchTimer { notch?.goOn(with: timer) }
    }

    func stop() {
        isRunning = false
        for tool in tools.values { tool.stop() }
        tools = [:]
    }

    func handOver() -> Handover {
        isRunning = false
        var next = Handover()
        for tool in tools.values { tool.handOver(to: &next) }
        tools = [:]
        return next
    }

    func run(_ action: ToolAction) throws(ActionFailure) {
        guard let tool = tools[action.tool] else { throw .toolOff }
        try tool.run(action)
    }

    private func follow() {
        guard isRunning else { return }
        let current = withObservationTracking {
            settings.settings
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
        for id in ToolID.allCases {
            if !current.isOn(id) {
                guard let tool = tools.removeValue(forKey: id) else { continue }
                tool.stop()
                tool.forget()
            } else if let tool = tools[id] {
                tool.settingsChanged()
            } else {
                let tool = create(id)
                tool.isSuspended = isSuspended
                tools[id] = tool
                tool.settingsChanged()
            }
        }
    }
}
