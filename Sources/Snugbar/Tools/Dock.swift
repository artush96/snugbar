import AppKit
import Observation
import SnugbarCore

/// Snugbar's own Dock at the bottom of the main screen.
@MainActor
@Observable
final class Dock: Tool {
    private static let lookEvery: TimeInterval = 4
    private static let badgesEvery = 2
    private static let longestLaunch: TimeInterval = 12

    private(set) var tiles: [DockTile] = []
    private(set) var badges: [String: String] = [:]
    /// Apps that were clicked and are still starting.
    private(set) var starting: Set<String> = []
    private(set) var countdown = Countdown()
    private(set) var battery: Battery?
    /// From the middle of the Dock.
    private(set) var pointer: CGFloat?
    /// The tile that follows the pointer.
    private(set) var dragged: (id: String, by: CGFloat)?
    private(set) var isCovered = false
    private(set) var isWanted = false
    /// Apple's Dock could not be hidden safely.
    private(set) var hasFailed = false
    private(set) var room: CGFloat = 1200

    @ObservationIgnored let settings: ConfigStore
    @ObservationIgnored private(set) weak var tools: ToolHost?
    @ObservationIgnored private let apple: any AppleDocking
    @ObservationIgnored private let power: any PowerReading
    @ObservationIgnored private let programs: @MainActor () -> [DockTile.Program]
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let showsWindow: Bool
    @ObservationIgnored private let ring: (() -> Void)?
    @ObservationIgnored private let message = MessagePanel()
    @ObservationIgnored private var window: DockWindow?
    @ObservationIgnored private var listeners: [(NotificationCenter, any NSObjectProtocol)] = []
    @ObservationIgnored private var clicks: Any?
    @ObservationIgnored private var looking: Timer?
    @ObservationIgnored private var ending: Timer?
    @ObservationIgnored private var turns = 0
    @ObservationIgnored private var glances = false
    @ObservationIgnored private var isBusy = false
    @ObservationIgnored private var isStopped = false
    @ObservationIgnored private var openMenus = 0
    @ObservationIgnored var isSuspended = false

    init(
        settings: ConfigStore, tools: ToolHost?, apple: any AppleDocking = AppleDock(),
        power: any PowerReading = PowerReader(),
        programs: @escaping @MainActor () -> [DockTile.Program] = Dock.running,
        now: @escaping () -> Date = { .now }, showsWindow: Bool = true, ring: (() -> Void)? = nil
    ) {
        self.settings = settings
        self.tools = tools
        self.apple = apple
        self.power = power
        self.programs = programs
        self.now = now
        self.showsWindow = showsWindow
        self.ring = ring
        battery = power.battery
        power.listen { [weak self] in
            guard let self else { return }
            self.battery = self.power.battery
        }
        listen()
    }

    var options: DockSettings { settings.settings.dock }
    var items: [DockItem] { options.items ?? [] }
    /// Widgets whose tool is off wait for it.
    var widgets: [DockWidget] {
        options.widgets.filter { widget in widget.tool.map { settings.settings.isOn($0) } ?? true }
    }
    var layout: DockLayout {
        DockLayout(
            tiles.map(\.kind), size: options.size, room: room, hover: options.hover,
            pointer: dragged == nil ? pointer : nil)
    }
    var isShown: Bool { options.hiding.isShown(isCovered: isCovered, isWanted: isWanted) }
    /// The tile under the pointer.
    var hovered: Int? { dragged == nil ? pointer.flatMap { layout.index(at: $0) } : nil }

    func run(_ action: ToolAction) throws(ActionFailure) {}

    func settingsChanged() {
        guard !isStopped else { return }
        if options.items == nil {
            let found = apple.items()
            settings.edit { $0.settings.dock.items = found }
        }
        if options.hidesAppleDock {
            hasFailed = !apple.hide()
            if hasFailed { settings.edit { $0.settings.dock.hidesAppleDock = false } }
        } else {
            apple.giveBack()
        }
        refresh()
        if showsWindow, window == nil { window = DockWindow(dock: self) }
        place()
        look()
        followTimer()
    }

    func stop() {
        isStopped = true
        apple.giveBack()
        for (center, listener) in listeners { center.removeObserver(listener) }
        listeners = []
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        for timer in [looking, ending] { timer?.invalidate() }
        (looking, ending) = (nil, nil)
        glance(false)
        power.stop()
        window?.close()
        window = nil
        message.close()
    }

    // MARK: What is in it

    static func running() -> [DockTile.Program] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated }
            .sorted { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
            .compactMap { app in
                app.bundleURL.map { DockTile.Program(bundleID: app.bundleIdentifier, path: Files.plain($0)) }
            }
    }

    func refresh() {
        guard !isStopped else { return }
        let found = DockTile.all(items: items, running: programs(), widgets: widgets)
        for tile in found where tile.isRunning { starting.remove(tile.id) }
        if tiles != found { tiles = found }
        place()
    }

    private func listen() {
        let space = NSWorkspace.shared.notificationCenter
        func on(
            _ center: NotificationCenter, _ name: Notification.Name,
            _ act: @escaping @MainActor (Dock) -> Void
        ) {
            listeners.append(
                (
                    center,
                    center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                        MainActor.assumeIsolated { if let self { act(self) } }
                    }
                ))
        }
        for name in [
            NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
        ] {
            on(space, name) {
                $0.refresh()
                $0.look()
            }
        }
        for name in [
            NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification,
        ] {
            on(space, name) { $0.look() }
        }
        on(.default, NSApplication.didChangeScreenParametersNotification) { $0.place() }
        on(.default, NSMenu.didBeginTrackingNotification) { $0.openMenus += 1 }
        on(.default, NSMenu.didEndTrackingNotification) {
            $0.openMenus = max($0.openMenus - 1, 0)
            $0.window?.checkPointer()
        }
    }

    // MARK: Place

    private var screen: NSScreen? { NSScreen.screens.first }

    private func place() {
        guard let screen else { return }
        let wide = screen.frame.width - 2 * Theme.Space.large
        if room != wide { room = wide }
        window?.update()
    }

    private func followTimer() {
        let isNeeded = options.hiding == .smart || options.showsBadges
        guard isNeeded != (looking != nil), showsWindow else { return }
        looking?.invalidate()
        looking = nil
        guard isNeeded else { return }
        let timer = Timer(timeInterval: Self.lookEvery, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        timer.tolerance = Self.lookEvery / 4
        RunLoop.main.add(timer, forMode: .common)
        looking = timer
        // A window that was let go elsewhere is noticed at once.
        if clicks == nil {
            clicks = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
                MainActor.assumeIsolated { self?.look() }
            }
        }
    }

    /// Whether a window lies where the Dock is, and what the badges say.
    private func look() {
        guard !isStopped, !isBusy, showsWindow, let window, let screen else { return }
        turns += 1
        glance(isShown && widgets.contains(.activity))
        let readsBadges = options.showsBadges && isShown && turns % Self.badgesEvery == 1
        if !options.showsBadges, !badges.isEmpty { badges = [:] }
        let readsWindows = options.hiding == .smart
        let area = window.restArea
        let top = screen.frame.maxY
        isBusy = true
        Task { [weak self, apple] in
            let covered =
                readsWindows
                ? await Task.detached(priority: .utility) { Self.isCovered(area, screenTop: top) }.value
                : false
            let badges = readsBadges ? await apple.badges() : nil
            guard let self else { return }
            self.isBusy = false
            guard !self.isStopped else { return }
            if self.isCovered != covered { self.isCovered = covered }
            if let badges, self.badges != badges { self.badges = badges }
            self.window?.update()
        }
    }

    /// Reads only places and sizes of windows, never their names.
    nonisolated private static func isCovered(_ area: CGRect, screenTop: CGFloat) -> Bool {
        let list =
            CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        // The window server counts from the top.
        let area = CGRect(x: area.minX, y: screenTop - area.maxY, width: area.width, height: area.height)
        return list.contains { window in
            guard window[kCGWindowLayer as String] as? Int == 0,
                (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                let rect = CGRect(dictionaryRepresentation: bounds)
            else { return false }
            return rect.intersects(area)
        }
    }

    private func glance(_ isOn: Bool) {
        guard glances != isOn, let stats = tools?.stats else {
            if !isOn { glances = false }
            return
        }
        glances = isOn
        stats.setGlanced(isOn)
    }

    // MARK: Pointer

    /// - Parameter x: from the middle, nil when the pointer left.
    func point(at x: CGFloat?) {
        // The menu of a tile belongs to the Dock.
        if x == nil, openMenus > 0 || dragged != nil { return }
        if pointer != x { pointer = x }
        let wants = x != nil
        if isWanted != wants { isWanted = wants }
        window?.update()
    }

    func drag(_ id: String, by distance: CGFloat) { dragged = (id, distance) }

    /// - Parameter isFar: let go far above the Dock, which takes it out.
    func drop(isFar: Bool) {
        guard let dragged else { return }
        self.dragged = nil
        guard let index = tiles.firstIndex(where: { $0.id == dragged.id }), let from = tiles[index].place
        else {
            return
        }
        if isFar { return remove(at: from) }
        let layout = layout
        let x = layout.slots[index].middle + dragged.by
        guard
            let target = tiles.indices.min(by: {
                abs(layout.slots[$0].middle - x) < abs(layout.slots[$1].middle - x)
            }),
            let to = tiles[target].place
        else { return }
        edit { DockOrder.move($0, from: from, to: to) }
    }

    // MARK: Changes

    private func edit(_ change: ([DockItem]) -> [DockItem]) {
        let items = change(items)
        settings.edit { $0.settings.dock.items = items }
        refresh()
    }

    func remove(at place: Int) {
        edit { items in items.enumerated().filter { $0.offset != place }.map(\.element) }
    }
    func addSpace() { edit { $0 + [DockItem(.space)] } }
    func readAppleDock() {
        let found = apple.items()
        edit { _ in found }
    }

    func keep(_ item: DockItem) {
        edit { items in items.contains { $0.isSame(as: item) } ? items : items + [item] }
    }

    // MARK: Using it

    /// Something that isn't an app of the user's Mac any more can't be opened.
    func click(_ tile: DockTile, reveals: Bool = false) {
        let url = URL(filePath: tile.path)
        switch tile.kind {
        case .app:
            if reveals { return NSWorkspace.shared.activateFileViewerSelecting([url]) }
            open([], with: tile)
        case .folder: window?.showFolder(tile)
        case .trash: NSWorkspace.shared.open(URL.homeDirectory.appending(path: ".Trash"))
        case .widget(let widget): click(widget)
        case .space, .line: break
        }
    }

    func open(_ files: [URL], with tile: DockTile) {
        if !tile.isRunning { start(tile.id) }
        let app =
            tile.bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            ?? URL(filePath: tile.path)
        let configuration = NSWorkspace.OpenConfiguration()
        Task { [weak self] in
            do {
                if files.isEmpty {
                    // To a running app this also brings a window back that lies in Apple's Dock.
                    _ = try await NSWorkspace.shared.openApplication(at: app, configuration: configuration)
                } else {
                    _ = try await NSWorkspace.shared.open(
                        files, withApplicationAt: app, configuration: configuration)
                }
            } catch {
                self?.starting.remove(tile.id)
                NSSound.beep()
            }
        }
    }

    private func start(_ id: String) {
        starting.insert(id)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.longestLaunch))
            self?.starting.remove(id)
        }
    }

    func click(_ widget: DockWidget) {
        switch widget {
        case .clock: NSWorkspace.shared.open(URL(filePath: "/System/Applications/Calendar.app"))
        case .battery:
            if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        case .activity: tools?.openWindow?(.stats)
        case .timer: window?.showLengths()
        case .awake:
            guard let awake = tools?.awake else { return }
            awake.isAwake ? awake.turnOff() : awake.turnOn(for: .untilOff)
        case .microphone: tools?.micMute?.toggle()
        case .mirror: tools?.mirror?.toggle()
        }
    }

    // MARK: Timer

    func startCountdown(minutes: Int) {
        countdown.start(minutes: minutes, at: now())
        followCountdown()
    }
    func toggleCountdown() {
        countdown.isPaused ? countdown.resume(at: now()) : countdown.pause(at: now())
        followCountdown()
    }
    func cancelCountdown() {
        countdown.cancel()
        followCountdown()
    }

    private func followCountdown() {
        ending?.invalidate()
        ending = nil
        guard let end = countdown.end else { return }
        let timer = Timer(timeInterval: max(end.timeIntervalSince(now()), 0), repeats: false) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.checkCountdown() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ending = timer
    }

    func checkCountdown() {
        guard let end = countdown.end else { return }
        guard end <= now() else { return followCountdown() }
        cancelCountdown()
        if let ring { return ring() }
        NSSound(named: "Glass")?.play()
        message.show(Strings.timerDone, symbol: "timer", seconds: 4)
    }
}
