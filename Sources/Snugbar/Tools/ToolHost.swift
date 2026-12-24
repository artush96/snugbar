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
    func run(_ action: ToolAction) throws(ActionFailure)
}

/// Keeps exactly the tools whose switch is on.
@MainActor
@Observable
final class ToolHost {
    private(set) var tools: [ToolID: any Tool] = [:]
    @ObservationIgnored private let settings: ConfigStore
    @ObservationIgnored private let make: @MainActor (ToolID, ConfigStore) -> any Tool
    @ObservationIgnored private var isRunning = false

    @ObservationIgnored var isSuspended = false {
        didSet { for tool in tools.values { tool.isSuspended = isSuspended } }
    }

    init(
        settings: ConfigStore,
        make: @escaping @MainActor (ToolID, ConfigStore) -> any Tool = { id, settings in
            switch id {
            case .keepAwake: KeepAwake(settings: settings)
            }
        }
    ) {
        self.settings = settings
        self.make = make
    }

    var awake: KeepAwake? { tools[.keepAwake] as? KeepAwake }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        follow()
    }

    func stop() {
        isRunning = false
        for tool in tools.values { tool.stop() }
        tools = [:]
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
                tools.removeValue(forKey: id)?.stop()
            } else if let tool = tools[id] {
                tool.settingsChanged()
            } else {
                let tool = make(id, settings)
                tool.isSuspended = isSuspended
                tools[id] = tool
                tool.settingsChanged()
            }
        }
    }
}
