import Observation
import SnugbarCore

/// The tools that are on, shown in the place of the clipboard list.
@MainActor
@Observable
final class ToolPicker {
    static let columns = 5

    var isShown = false {
        didSet {
            query = ""
            selection = nil
            if isShown { tools.cleaner?.checkSpace() }
        }
    }
    var query = "" {
        didSet { if query != oldValue { selection = nil } }
    }
    private var selection: ToolID?

    @ObservationIgnored private let store: ConfigStore
    @ObservationIgnored private let tools: ToolHost

    init(store: ConfigStore, tools: ToolHost) {
        self.store = store
        self.tools = tools
    }

    /// Remembered for the next time.
    var look: ToolLook {
        get { store.settings.toolLook }
        set { store.edit { $0.settings.toolLook = newValue } }
    }

    var hasTools: Bool { !tools.tools.isEmpty }

    var found: [ToolID] {
        let words = query.split(whereSeparator: \.isWhitespace)
        return ToolID.allCases.filter { id in
            tools.tools[id] != nil
                && words.allSatisfy { SettingsPane(id).title.localizedStandardContains($0) }
        }
    }

    /// The first one until another is chosen, so Return always has something to open.
    var selected: ToolID? {
        let found = found
        return selection.flatMap { found.contains($0) ? $0 : nil } ?? found.first
    }

    func move(by step: Int) {
        let found = found
        guard let selected, let index = found.firstIndex(of: selected) else { return }
        // From a full row down into the last, shorter one.
        let next = min(max(index + step, 0), found.count - 1)
        if abs(step) > 1, index / Self.columns == next / Self.columns { return }
        selection = found[next]
    }

    /// One short fact, or nothing.
    func status(of id: ToolID) -> String {
        switch id {
        case .keepAwake:
            guard let awake = tools.awake, awake.isAwake else { return "" }
            return awake.end.map(Strings.until) ?? Strings.on
        case .micMute: return tools.micMute?.isMuted == true ? Strings.muted : ""
        case .watch: return tools.watch?.current.first.map { Strings.inUse(by: $0.user) } ?? ""
        case .mirror: return tools.mirror?.isOpen == true ? Strings.on : ""
        case .keys:
            guard let keys = tools.keys else { return "" }
            return keys.isRecording ? Strings.recordingKeys : keys.isShowing ? Strings.on : ""
        case .cleaner: return tools.cleaner?.free.map(Strings.freeSpace) ?? ""
        case .stats: return tools.stats?.processor.values.last.map { Strings.share($0) } ?? ""
        case .rules: return tools.rules?.held.isEmpty == false ? Strings.waitingForYou : ""
        case .torrents: return tools.torrents.map { $0.loading.isEmpty ? "" : Strings.speed($0.down) } ?? ""
        case .mouse, .uninstaller, .background, .archives, .notch, .dock: return ""
        }
    }
}
