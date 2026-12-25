import AppKit
import Observation
import SnugbarCore

/// Snugbar's own Dock at the bottom of the main screen.
@MainActor
@Observable
final class Dock: Tool {
    private static let lookEvery: TimeInterval = 4
    private static let badgesEvery = 2
    private static let mostPictures = 40
    private static let rememberEvery: TimeInterval = 10
    private static let rememberWait: Duration = .milliseconds(900)
    private static let longestLaunch: TimeInterval = 12

    private(set) var tiles: [DockTile] = []
    /// What has an icon in the menu bar.
    private(set) var barTiles: [DockTile] = []
    private(set) var isTrashFull = false
    /// The newest files of the folders that are shown as a stack.
    private(set) var stacks: [String: [NSImage]] = [:]
    private(set) var badges: [String: String] = [:]
    private(set) var minimized: [AppWindow] = []
    /// The last good picture of a window. Only in memory, and only as long as the window is there.
    private(set) var windowPictures: [UInt32: NSImage] = [:]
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
    /// Where the pointer is on the screen.
    @ObservationIgnored let mouse: () -> NSPoint
    @ObservationIgnored private let showsWindow: Bool
    @ObservationIgnored private let ring: (() -> Void)?
    @ObservationIgnored private let message = MessagePanel()
    @ObservationIgnored private let readsTrash: () -> Bool
    @ObservationIgnored let removed: RemovedFiles
    @ObservationIgnored private let windows: any WindowReading
    @ObservationIgnored private var isFollowing = false
    @ObservationIgnored private var pictureOwners: [UInt32: String] = [:]
    /// The oldest first.
    @ObservationIgnored private var pictureAges: [UInt32] = []
    @ObservationIgnored private var remembered: [String: Date] = [:]
    @ObservationIgnored private var remembering: Task<Void, Never>?
    @ObservationIgnored private var window: DockWindow?
    @ObservationIgnored private var icons: DockBarIcons?
    @ObservationIgnored private let watcher = FolderWatcher()
    @ObservationIgnored private var watched: [String: DockFolder] = [:]
    /// A card or menu over the Dock keeps it there.
    @ObservationIgnored var isHeld = false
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
        windows: any WindowReading = AppWindows(),
        programs: @escaping @MainActor () -> [DockTile.Program] = Dock.running,
        now: @escaping () -> Date = { .now },
        mouse: @escaping () -> NSPoint = { NSEvent.mouseLocation }, showsWindow: Bool = true,
        removed: RemovedFiles = RemovedFiles(
            file: ConfigStore.defaultFile.deletingLastPathComponent().appending(path: "Dock/removed.json"),
            most: 5, finder: FinderTrash.move, byHand: true),
        readsTrash: @escaping () -> Bool = { FinderTrash.isFull() }, ring: (() -> Void)? = nil
    ) {
        self.removed = removed
        self.windows = windows
        self.readsTrash = readsTrash
        self.settings = settings
        self.tools = tools
        self.apple = apple
        self.power = power
        self.programs = programs
        self.now = now
        self.mouse = mouse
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
    func isReady(_ widget: DockWidget) -> Bool { widget.tool.map { settings.settings.isOn($0) } ?? true }
    private func shows(_ widget: DockWidget) -> Bool { tiles.contains { $0.kind == .widget(widget) } }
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
        prepareItems()
        if options.hidesAppleDock {
            hasFailed = !apple.hide()
            if hasFailed { settings.edit { $0.settings.dock.hidesAppleDock = false } }
        } else {
            apple.giveBack()
        }
        refresh()
        if showsWindow, window == nil {
            window = DockWindow(dock: self)
            icons = DockBarIcons(dock: self)
        }
        followStacks()
        followWindows()
        if !options.showsPreviews { forgetPictures() }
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
        windows.stop()
        remembering?.cancel()
        forgetPictures()
        watcher.stop()
        icons?.stop()
        icons = nil
        window?.close()
        window = nil
        message.close()
    }

    func forget() { removed.forget() }

    // MARK: What is in it

    private func prepareItems() {
        var items = options.items ?? []
        let isFirst = options.items == nil
        guard isFirst || items.contains(where: { $0.kind == .folder && $0.folder == nil }) else { return }
        let found = apple.items()
        if isFirst {
            items = DockItem.arranged(
                found, widgets: DockItem.startWidgets.map { DockItem(.widget, widget: $0) })
        }
        for index in items.indices where items[index].kind == .folder && items[index].folder == nil {
            items[index].folder = found.first { $0.isSame(as: items[index]) }?.folder ?? DockFolder()
        }
        settings.edit { $0.settings.dock.items = DockItem.completed(items) }
    }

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
        let running = programs()
        // An app that ended takes its windows along.
        let gone = minimized.filter { window in !running.contains { $0.path == window.app } }
        if !gone.isEmpty { minimized.removeAll(where: gone.contains) }
        for (id, app) in pictureOwners where !running.contains(where: { $0.path == app }) {
            forgetPicture(id)
        }
        let found = DockTile.adding(
            minimized, to: DockTile.all(items: items, running: running, isReady: isReady))
        let inBar = DockTile.inMenuBar(items: items, running: running, isReady: isReady)
        if barTiles != inBar { barTiles = inBar }
        for tile in found where tile.isRunning { starting.remove(tile.id) }
        if tiles != found { tiles = found }
        let isFull = readsTrash()
        if isTrashFull != isFull { isTrashFull = isFull }
        place()
    }

    /// macOS wakes us when something in such a folder changes. Read for the first time, it may ask the user.
    private func followStacks() {
        var wanted: [String: DockFolder] = [:]
        for item in items {
            if item.kind == .folder, let look = item.folder, look.isStack { wanted[item.path] = look }
        }
        guard wanted != watched else { return }
        watched = wanted
        stacks = stacks.filter { wanted[$0.key] != nil }
        watcher.stop()
        guard !wanted.isEmpty else { return }
        watcher.start(wanted.keys.map { URL(filePath: $0) }) { [weak self] in self?.readStacks() }
        readStacks()
    }

    private func readStacks() {
        for (path, look) in watched {
            Task { [weak self] in
                let files = await DockFiles.read(path, order: look.order, most: 3)?.files ?? []
                var pictures: [NSImage] = []
                for file in files { pictures.append(await DockFiles.picture(of: file, side: 128)) }
                guard let self, self.watched[path] == look else { return }
                self.stacks[path] = pictures
            }
        }
    }

    // MARK: Windows

    var canTakePictures: Bool { windows.canTakePictures }

    private func followWindows() {
        guard options.showsMinimized != isFollowing else { return }
        isFollowing = options.showsMinimized
        guard isFollowing else {
            windows.stop()
            minimized = []
            return refresh()
        }
        followNewApps()
        for app in programs() { readMinimized(of: app.path) }
    }

    private func followNewApps() {
        guard isFollowing, !isStopped else { return }
        windows.follow { [weak self] app in
            Task {
                // Until the window has arrived.
                try? await Task.sleep(for: .milliseconds(400))
                self?.readMinimized(of: app)
            }
        }
    }

    func readMinimized(of app: String) {
        Task { [weak self, windows] in
            let found = await windows.windows(of: app)
            guard let self, !self.isStopped, self.isFollowing else { return }
            self.take(found, of: app)
        }
    }

    private func take(_ found: [AppWindow], of app: String) {
        // Those that were there keep their place, a new one comes last.
        let new = found.filter(\.isMinimized)
        let kept = minimized.compactMap { old in
            old.app == app ? new.first { $0.id == old.id } : old
        }
        let all = kept + new.filter { window in !kept.contains { $0.id == window.id } }
        guard all != minimized else { return }
        minimized = all
        refresh()
    }

    /// - Returns: the windows of an app, the ones on the screen first.
    func windows(of tile: DockTile) async -> [AppWindow] {
        guard options.showsPreviews, tile.kind == .app, tile.isRunning, windows.canRead else { return [] }
        let found = await windows.windows(of: tile.path)
        guard !isStopped else { return [] }
        if isFollowing { take(found, of: tile.path) }
        return found.filter { !$0.isMinimized } + found.filter(\.isMinimized)
    }

    /// - Parameter found: every window of the app.
    func takePictures(of found: [AppWindow], app: String) async {
        // Pictures of windows that are gone are no use to anyone.
        let known = Set(found.map(\.id))
        for id in pictureOwners.keys where pictureOwners[id] == app && !known.contains(id) {
            forgetPicture(id)
        }
        await windows.pictures(of: found) { [weak self] id, picture in
            guard let self, !self.isStopped, self.options.showsPreviews else { return }
            self.forgetPicture(id)
            self.pictureOwners[id] = app
            self.pictureAges.append(id)
            self.windowPictures[id] = picture
            if self.pictureAges.count > Self.mostPictures { self.forgetPicture(self.pictureAges[0]) }
        }
    }

    private func forgetPictures() {
        for id in pictureAges { forgetPicture(id) }
        remembered = [:]
    }

    private func forgetPicture(_ id: UInt32) {
        pictureOwners[id] = nil
        pictureAges.removeAll { $0 == id }
        if windowPictures[id] != nil { windowPictures[id] = nil }
    }

    /// macOS gives no good picture of a window that was minimised or that Stage Manager put aside. So it is taken while the
    /// window is in front, not more often than needed.
    func rememberWindows(of app: String) {
        guard options.showsPreviews, windows.canTakePictures, windows.canRead,
            now().timeIntervalSince(remembered[app] ?? .distantPast) > Self.rememberEvery
        else { return }
        remembering?.cancel()
        remembering = Task { [weak self, windows] in
            // Until it stands still. Someone who only passes by costs nothing.
            try? await Task.sleep(for: Self.rememberWait)
            guard !Task.isCancelled else { return }
            let found = await windows.windows(of: app)
            guard let self, !Task.isCancelled, !self.isStopped else { return }
            self.remembered[app] = self.now()
            await self.takePictures(of: found, app: app)
        }
    }

    func bringUp(_ window: AppWindow) {
        Task {
            await windows.bringUp(window)
            readMinimized(of: window.app)
        }
    }

    func end(_ window: AppWindow) async {
        await windows.close(window)
        try? await Task.sleep(for: .milliseconds(300))
        if isFollowing { readMinimized(of: window.app) }
    }

    func window(_ id: UInt32) -> AppWindow? { minimized.first { $0.id == id } }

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
                $0.followNewApps()
                $0.look()
            }
        }
        for name in [
            NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification,
        ] {
            on(space, name) { $0.look() }
        }
        on(space, NSWorkspace.didActivateApplicationNotification) {
            guard let app = NSWorkspace.shared.frontmostApplication, app.activationPolicy == .regular,
                let path = app.bundleURL.map(Files.plain)
            else { return }
            $0.rememberWindows(of: path)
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
        guard looking == nil, showsWindow else { return }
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
        glance(
            isShown && shows(.activity) || barTiles.contains { $0.kind == .widget(.activity) })
        let isFull = readsTrash()
        if isTrashFull != isFull { isTrashFull = isFull }
        if turns % Self.badgesEvery == 1, isFollowing {
            followNewApps()
            // One can also be closed while it is minimised, and nobody tells us.
            for app in Set(minimized.map(\.app)) { readMinimized(of: app) }
        }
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
        if x == nil, openMenus > 0 || isHeld || dragged != nil { return }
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
        guard let index = tiles.firstIndex(where: { $0.id == dragged.id }) else { return }
        guard let from = tiles[index].place, items.indices.contains(from) else {
            // A running app that wasn't kept until now.
            guard !isFar, tiles[index].kind == .app else { return }
            return keep(
                DockItem(.app, path: tiles[index].path, bundleID: tiles[index].bundleID),
                at: layout.slots[index].middle + dragged.by)
        }
        if isFar { return remove(at: from) }
        guard let to = landingPlace(at: layout.slots[index].middle + dragged.by) else { return }
        edit { DockOrder.move($0, from: from, to: to) }
    }

    /// The place among the kept items for something let go here.
    private func landingPlace(at x: CGFloat) -> Int? {
        layout.landing(at: x).map {
            DockOrder.place(in: $0.bar.tiles, before: $0.tile, tiles: tiles, count: items.count)
        }
    }

    /// Where the dragged icon would land.
    var mark: CGFloat? {
        guard let dragged, let index = tiles.firstIndex(where: { $0.id == dragged.id }) else { return nil }
        let layout = layout
        return layout.landing(at: layout.slots[index].middle + dragged.by)?.mark
    }

    // MARK: Changes

    private func edit(_ change: ([DockItem]) -> [DockItem]) {
        let items = change(items)
        settings.edit { $0.settings.dock.items = items }
        refresh()
    }

    func remove(at place: Int) {
        guard items.indices.contains(place), items[place].canGo else { return }
        edit { items in items.enumerated().filter { $0.offset != place }.map(\.element) }
    }

    /// Spaces, lines, splits and widgets.
    /// - Parameter place: in front of which item. Nil puts it at the end.
    func add(_ item: DockItem, before place: Int? = nil) {
        guard !items.contains(where: { $0.isSame(as: item) }) else { return }
        edit { items in
            var items = items
            items.insert(item, at: min(place ?? items.count, items.count))
            return items
        }
    }

    func move(from: Int, to: Int) { edit { DockOrder.move($0, from: from, to: to) } }
    func show(at place: Int, in spot: DockSpot) { change(place) { $0.spot = spot } }
    func change(_ place: Int, _ change: (inout DockItem) -> Void) {
        guard items.indices.contains(place) else { return }
        edit { items in
            var items = items
            change(&items[place])
            return items
        }
        followStacks()
    }

    /// Apps and folders new, the widgets stay.
    func readAppleDock() {
        let found = apple.items()
        edit { items in DockItem.arranged(found, widgets: items.filter { $0.kind == .widget }) }
        followStacks()
    }

    /// Behind the last item of its kind, or where it was let go.
    func keep(_ item: DockItem, at x: CGFloat? = nil) {
        var item = item
        if item.kind == .folder, item.folder == nil { item.folder = DockFolder() }
        let place = x.flatMap(landingPlace) ?? items.lastIndex { $0.kind == item.kind }.map { $0 + 1 }
        add(item, before: place)
    }

    // MARK: Trash

    /// - Returns: false when something stayed where it was.
    @discardableResult
    func trash(_ files: [URL]) async -> Bool {
        let marks = files.compactMap { url in FileMark(Files.plain(url)).map { (mark: $0, size: Int64(0)) } }
        let title = files.count == 1 ? files[0].lastPathComponent : Strings.files(files.count)
        let stayed = await removed.remove(marks, title: title)
        refresh()
        let isDone = stayed.isEmpty && marks.count == files.count
        if !isDone, showsWindow { message.show(Strings.dockTrashFailed, symbol: "trash.slash", seconds: 4) }
        return isDone
    }

    func putBackLast() {
        guard let last = removed.groups.first else { return }
        Task {
            if !(await removed.putBack(last.id)) { NSSound.beep() }
            refresh()
        }
    }

    /// Finder deletes, after the user agreed here.
    func askToEmptyTrash() {
        Task {
            let alert = NSAlert()
            alert.messageText = Strings.dockEmptyAsk
            alert.informativeText = Strings.dockEmptyNote
            alert.addButton(withTitle: Strings.dockEmptyTrash).hasDestructiveAction = true
            alert.addButton(withTitle: Strings.cancel)
            // Return must not delete.
            alert.buttons[0].keyEquivalent = ""
            alert.buttons[1].keyEquivalent = "\r"
            NSApplication.shared.activate(ignoringOtherApps: true)
            alert.window.level = .floating
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            if await FinderTrash.empty() == .notAllowed {
                message.show(Strings.dockNoFinder, symbol: "trash.slash", seconds: 6)
            }
            refresh()
        }
    }

    // MARK: Using it

    /// - Parameter anchor: what was clicked, in the Dock or in the menu bar.
    func click(_ tile: DockTile, reveals: Bool = false, from anchor: DockAnchor = .dock) {
        switch tile.kind {
        case .app:
            if reveals {
                return NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: tile.path)])
            }
            open([], with: tile)
        case .folder: window?.showFolder(tile, from: anchor)
        case .trash: FinderTrash.open()
        case .widget(let widget): click(widget, tile, from: anchor)
        case .window(let id): if let window = window(id) { bringUp(window) }
        case .space, .line, .split: break
        }
    }

    func showMenu(_ tile: DockTile, from anchor: DockAnchor) { window?.showMenu(tile, from: anchor) }
    func showCard(_ tile: DockTile, from anchor: DockAnchor = .dock) { window?.showCard(tile, from: anchor) }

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

    /// Switches switch. The others have more to show, so they open their card.
    private func click(_ widget: DockWidget, _ tile: DockTile, from anchor: DockAnchor) {
        switch widget {
        case .clock, .battery, .activity, .timer: showCard(tile, from: anchor)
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
