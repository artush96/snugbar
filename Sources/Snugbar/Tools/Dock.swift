import AppKit
import Observation
import SnugbarCore

/// Snugbar's own Dock at an edge of the main screen or of every screen.
@MainActor
@Observable
final class Dock: Tool {
    private static let lookEvery: TimeInterval = 4
    private static let badgesEvery = 2
    private static let mostPictures = 40
    private static let rememberEvery: TimeInterval = 10
    private static let rememberWait: Duration = .milliseconds(900)
    private static let longestLaunch: TimeInterval = 12
    /// Two jumps.
    private static let arrival: Duration = .milliseconds(1100)
    /// Browsers say this to the Dock of the Mac, with the path of the file.
    private static let downloaded = Notification.Name("com.apple.DownloadFileFinished")
    private static let calendarEvery: TimeInterval = 60
    private static let quickCopy: Duration = .milliseconds(800)
    private static let longestCopy: TimeInterval = 3600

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
    /// How often something was dropped into a tile. Each time it swallows once.
    private(set) var swallowed: [String: Int] = [:]
    private(set) var countdown = Countdown()
    private(set) var battery: Battery?
    /// Only in memory, and only while the widget is there.
    private(set) var meeting: Meeting?
    private(set) var meetingAccess = MeetingAccess.notAsked
    /// One for each screen that has a Dock. The one with the menu bar is first.
    private(set) var places: [DockPlace] = []
    /// Apple's Dock could not be hidden safely.
    private(set) var hasFailed = false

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
    @ObservationIgnored let isDisk: (URL) -> Bool
    @ObservationIgnored private let eject: (URL) async -> Bool
    @ObservationIgnored private let sound: ((DockSound) -> Void)?
    @ObservationIgnored let paths: SafePaths
    @ObservationIgnored let note: DockNote
    @ObservationIgnored private let makeCalendar: () -> any MeetingReading
    /// Nil without the widget, so nothing of the calendar stays open.
    @ObservationIgnored private var calendar: (any MeetingReading)?
    @ObservationIgnored private var lastCalendar = Date.distantPast
    /// What was last moved into each folder. Only in memory.
    @ObservationIgnored private var lastMoved: [String: [DroppedFiles.Moved]] = [:]
    @ObservationIgnored private let windows: any WindowReading
    @ObservationIgnored private var isFollowing = false
    @ObservationIgnored private var pictureOwners: [UInt32: String] = [:]
    /// The oldest first.
    @ObservationIgnored private var pictureAges: [UInt32] = []
    @ObservationIgnored private var remembered: [String: Date] = [:]
    @ObservationIgnored private var remembering: Task<Void, Never>?
    @ObservationIgnored private let screens: () -> [DockScreen]
    @ObservationIgnored private var icons: DockBarIcons?
    @ObservationIgnored private let watcher = FolderWatcher()
    @ObservationIgnored private var watched: [String: DockFolder] = [:]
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

    var hasOpenMenu: Bool { openMenus > 0 }

    init(
        settings: ConfigStore, tools: ToolHost?, apple: any AppleDocking = AppleDock(),
        power: any PowerReading = PowerReader(),
        windows: any WindowReading = AppWindows(),
        programs: @escaping @MainActor () -> [DockTile.Program] = Dock.running,
        now: @escaping () -> Date = { .now },
        mouse: @escaping () -> NSPoint = { NSEvent.mouseLocation },
        screens: @escaping () -> [DockScreen] = { DockScreen.all }, showsWindow: Bool = true,
        removed: RemovedFiles = RemovedFiles(
            file: ConfigStore.defaultFile.deletingLastPathComponent().appending(path: "Dock/removed.json"),
            most: 5, finder: FinderTrash.move, byHand: true),
        home: String = Files.home, note: DockNote = DockNote(),
        meetings: @escaping () -> any MeetingReading = { CalendarMeetings() },
        readsTrash: @escaping () -> Bool = { FinderTrash.isFull() },
        isDisk: @escaping (URL) -> Bool = DockDisk.isDisk,
        eject: @escaping (URL) async -> Bool = DockDisk.eject, sound: ((DockSound) -> Void)? = nil,
        ring: (() -> Void)? = nil
    ) {
        self.isDisk = isDisk
        self.eject = eject
        self.sound = sound
        self.removed = removed
        paths = SafePaths(home: home)
        self.note = note
        makeCalendar = meetings
        self.windows = windows
        self.readsTrash = readsTrash
        self.settings = settings
        self.tools = tools
        self.apple = apple
        self.power = power
        self.programs = programs
        self.now = now
        self.mouse = mouse
        self.screens = screens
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
    private func showsInMenuBar(_ widget: DockWidget) -> Bool {
        barTiles.contains { $0.kind == .widget(widget) }
    }
    /// On the screen with the menu bar. Nil only while the Mac has no screen.
    var main: DockPlace? { places.first }

    func run(_ action: ToolAction) throws(ActionFailure) {}

    func settingsChanged() {
        guard !isStopped else { return }
        prepareItems()
        if options.hidesAppleDock {
            hasFailed = !apple.hide(from: options.side)
            if hasFailed { settings.edit { $0.settings.dock.hidesAppleDock = false } }
        } else {
            apple.giveBack()
        }
        refresh()
        if showsWindow, icons == nil { icons = DockBarIcons(dock: self) }
        followStacks()
        followWindows()
        if !options.showsPreviews { forgetPictures() }
        place()
        look()
        followTimer()
    }

    /// The Mac's Dock stays hidden, so it doesn't come and go during an update.
    func handOver(to next: inout Handover) {
        if countdown.isRunning || countdown.isPaused { next.dockTimer = countdown }
        apple.handOver()
        end()
    }

    func stop() {
        apple.giveBack()
        end()
    }

    private func end() {
        isStopped = true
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
        for place in places { place.close() }
        places = []
        message.close()
        note.save()
        leaveCalendar()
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
        if shows(.notes) || showsInMenuBar(.notes) { note.load() }
        followCalendar()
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
        let center = DistributedNotificationCenter.default()
        listeners.append(
            (
                center,
                center.addObserver(forName: Self.downloaded, object: nil, queue: .main) { [weak self] note in
                    guard let path = note.object as? String else { return }
                    MainActor.assumeIsolated { self?.downloadFinished(path) }
                }
            ))
        on(.default, NSMenu.didBeginTrackingNotification) { $0.openMenus += 1 }
        on(.default, NSMenu.didEndTrackingNotification) {
            $0.openMenus = max($0.openMenus - 1, 0)
            for place in $0.places { place.window?.checkPointer() }
        }
    }

    // MARK: Place

    /// The screens that have a Dock, with the room it may use.
    private var wantedScreens: [DockScreen] {
        let all = screens()
        let wanted = options.screens == .all ? all : Array(all.prefix(1))
        return options.hidesAppleDock ? wanted.map(\.withoutMacDock) : wanted
    }

    /// macOS doesn't always tell when the room changes, for example when its own Dock goes.
    func checkPlace() { if places.map(\.screen) != wantedScreens { place() } }

    /// Screens come and go. A Dock that stays keeps its state.
    private func place() {
        guard !isStopped else { return }
        let wanted = wantedScreens
        if places.map(\.screen.id) != wanted.map(\.id) {
            let old = places
            places = wanted.map { screen in
                old.first { $0.screen.id == screen.id } ?? DockPlace(dock: self, screen: screen)
            }
            for place in old where !places.contains(where: { $0 === place }) { place.close() }
        }
        for (place, screen) in zip(places, wanted) {
            if showsWindow { place.open() }
            place.update(screen)
        }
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
        guard !isStopped, !isBusy, showsWindow else { return }
        turns += 1
        checkPlace()
        let isShown = places.contains(where: \.isShown)
        let counting = DockWidget.allCases.filter { $0.tool == .stats }
        glance(isShown && counting.contains(where: shows) || counting.contains(where: showsInMenuBar))
        if isShown || showsInMenuBar(.meeting) { followCalendar() }
        let isFull = readsTrash()
        if isTrashFull != isFull { isTrashFull = isFull }
        if turns % Self.badgesEvery == 1, isFollowing {
            followNewApps()
            // One can also be closed while it is minimised, and nobody tells us.
            for app in Set(minimized.map(\.app)) { readMinimized(of: app) }
        }
        let readsBadges = options.showsBadges && isShown && turns % Self.badgesEvery == 1
        if !options.showsBadges, !badges.isEmpty { badges = [:] }
        let hiding = options.hiding
        let areas = places.map { (id: $0.screen.id, rect: $0.window?.restArea ?? .zero) }
        // The window server counts from the top of the screen with the menu bar.
        let top = screens().first?.frame.maxY ?? 0
        isBusy = true
        Task { [weak self, apple] in
            let covered = await Task.detached(priority: .utility) {
                switch hiding {
                case .smart:
                    zip(Self.areCovered(areas.map(\.rect), screenTop: top), FullScreen.isOn(areas.map(\.id)))
                        .map { $0 || $1 }
                case .fullScreen: FullScreen.isOn(areas.map(\.id))
                case .never, .always: areas.map { _ in false }
                }
            }.value
            let badges = readsBadges ? await apple.badges() : nil
            guard let self else { return }
            self.isBusy = false
            guard !self.isStopped else { return }
            if let badges, self.badges != badges { self.badges = badges }
            for (area, isCovered) in zip(areas, covered) {
                self.places.first { $0.screen.id == area.id }?.setCovered(isCovered)
            }
        }
    }

    /// Reads only places and sizes of windows, never their names.
    nonisolated private static func areCovered(_ areas: [CGRect], screenTop: CGFloat) -> [Bool] {
        let list =
            CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        let windows = list.compactMap { window -> CGRect? in
            guard window[kCGWindowLayer as String] as? Int == 0,
                (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                let rect = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            return CGRect(x: rect.minX, y: screenTop - rect.maxY, width: rect.width, height: rect.height)
        }
        return areas.map { area in windows.contains { $0.intersects(area) } }
    }

    private func glance(_ isOn: Bool) {
        guard glances != isOn, let stats = tools?.stats else {
            if !isOn { glances = false }
            return
        }
        glances = isOn
        stats.setGlanced(isOn)
    }

    // MARK: Changes

    private func edit(_ change: ([DockItem]) -> [DockItem]) {
        let items = change(items)
        settings.edit { $0.settings.dock.items = items }
        refresh()
    }

    /// Dragged out of the Dock.
    func takeOut(at place: Int) {
        guard items.indices.contains(place), items[place].canGo else { return }
        play(.takeOut)
        remove(at: place)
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
    /// - Parameter place: in front of which item.
    func keep(_ item: DockItem, before place: Int? = nil) {
        var item = item
        if item.kind == .folder, item.folder == nil { item.folder = DockFolder() }
        let place = place ?? items.lastIndex { $0.kind == item.kind }.map { $0 + 1 }
        add(item, before: place)
    }

    // MARK: Trash

    private func play(_ sound: DockSound) {
        if let own = self.sound { own(sound) } else if showsWindow { sound.play() }
    }

    private func swallow(_ id: String) { swallowed[id, default: 0] += 1 }

    func eject(_ disks: [URL]) async {
        for disk in disks where !(await eject(disk)) {
            if showsWindow {
                message.show(Strings.dockEjectFailed(disk.lastPathComponent), symbol: "eject", seconds: 4)
            }
        }
    }

    /// - Returns: false when something stayed where it was.
    @discardableResult
    func trash(_ files: [URL]) async -> Bool {
        // Read now, while they are still there.
        let paths =
            tools?.uninstaller == nil ? [] : files.filter { $0.pathExtension == "app" }.map(Files.plain)
        let apps =
            paths.isEmpty ? [] : await Task.detached { paths.compactMap(LeftoverFinder.identity) }.value
        let marks = files.compactMap { url in FileMark(Files.plain(url)).map { (mark: $0, size: Int64(0)) } }
        let title = files.count == 1 ? files[0].lastPathComponent : Strings.files(files.count)
        let stayed = await removed.remove(marks, title: title)
        refresh()
        let isDone = stayed.isEmpty && marks.count == files.count
        if stayed.count < marks.count {
            play(.trash)
            if let tile = tiles.first(where: { $0.kind == .trash }) { swallow(tile.id) }
        }
        for app in apps where FileMark(app.path) == nil { tools?.uninstaller?.wasTrashed(app) }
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

    // MARK: Files dropped on a folder

    /// - Returns: false when something stayed where it was.
    @discardableResult
    func place(_ drop: DroppedFiles, in tile: DockTile) async -> Bool {
        let name = DockPictures.name(of: tile)
        // Most are done at once and need no words.
        let waiting = Task { [weak self] in
            try? await Task.sleep(for: Self.quickCopy)
            guard !Task.isCancelled, let self, !self.isStopped, self.showsWindow else { return false }
            self.message.show(
                Strings.dockCopying(drop.files.count, name), symbol: "doc.on.doc", seconds: Self.longestCopy)
            return true
        }
        let result = await drop.run()
        waiting.cancel()
        let wasShown = await waiting.value
        guard !isStopped else { return result.failed == 0 }
        if result.failed < drop.files.count { swallow(tile.id) }
        if !result.moved.isEmpty { lastMoved[tile.path] = result.moved }
        guard showsWindow else { return result.failed == 0 }
        if result.failed > 0 {
            message.show(
                result.isRefused
                    ? Strings.dockDropRefused(name) : Strings.dockDropFailed(result.failed),
                symbol: "folder.badge.questionmark", seconds: 5)
        } else if wasShown {
            message.show(Strings.dockCopied(drop.files.count, name), symbol: "checkmark", seconds: 2)
        }
        return result.failed == 0
    }

    /// What "Put Back" would take out of this folder again.
    func lastDrop(in tile: DockTile) -> String? {
        lastMoved[tile.path].map {
            $0.count == 1 ? ($0[0].to as NSString).lastPathComponent : Strings.files($0.count)
        }
    }

    @discardableResult
    func putBackDrop(in tile: DockTile) async -> Bool {
        guard let moved = lastMoved.removeValue(forKey: tile.path) else { return false }
        let isDone = await DroppedFiles.putBack(moved)
        if !isDone, showsWindow { NSSound.beep() }
        return isDone
    }

    // MARK: Using it

    /// - Parameter anchor: what was clicked, in the Dock or in the menu bar.
    func click(_ tile: DockTile, reveals: Bool = false, from anchor: DockAnchor? = nil) {
        switch tile.kind {
        case .app:
            if reveals {
                return NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: tile.path)])
            }
            open([], with: tile)
        case .folder:
            if reveals {
                return NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: tile.path)])
            }
            window(of: anchor)?.showFolder(tile, from: anchor)
        case .trash: FinderTrash.open()
        case .widget(let widget): click(widget, tile, from: anchor)
        case .window(let id): if let window = window(id) { bringUp(window) }
        case .space, .line, .split: break
        }
    }

    /// Without an anchor, and for the menu bar, it is the Dock of the main screen.
    private func window(of anchor: DockAnchor?) -> DockWindow? {
        if case .dock(let place) = anchor { return place.window }
        return main?.window
    }
    func showMenu(_ tile: DockTile, from anchor: DockAnchor) {
        window(of: anchor)?.showMenu(tile, from: anchor)
    }
    func showCard(_ tile: DockTile, from anchor: DockAnchor? = nil) {
        window(of: anchor)?.showCard(tile, from: anchor)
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

    /// The folder jumps, as in the Dock of the Mac. The path is used here and then forgotten.
    func downloadFinished(_ path: String) {
        let folder = (path as NSString).deletingLastPathComponent
        guard !isStopped,
            let tile = tiles.first(where: {
                $0.kind == .folder && ($0.path == folder || Files.realPath($0.path) == Files.realPath(folder))
            }), starting.insert(tile.id).inserted
        else { return }
        // There is room to jump only while the window is larger.
        for place in places { place.window?.update() }
        Task { [weak self] in
            try? await Task.sleep(for: Self.arrival)
            guard let self else { return }
            self.starting.remove(tile.id)
            for place in self.places { place.window?.update() }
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
    private func click(_ widget: DockWidget, _ tile: DockTile, from anchor: DockAnchor?) {
        switch widget {
        case .clock, .battery, .activity, .timer, .meeting, .notes, .copies, .network, .storage:
            showCard(tile, from: anchor)
        case .awake:
            guard let awake = tools?.awake else { return }
            awake.isAwake ? awake.turnOff() : awake.turnOn(for: .untilOff)
        case .microphone: tools?.micMute?.toggle()
        case .mirror: tools?.mirror?.toggle()
        }
    }

    func closeCards() { for place in places { place.window?.closeCard() } }

    // MARK: Copies

    /// The card has the keyboard, so it must be gone before anything is pasted.
    func use(_ clip: Clip) {
        closeCards()
        Task { [tools] in await tools?.copies?.use(clip) }
    }

    func openHistory() {
        closeCards()
        tools?.copies?.openHistory()
    }

    // MARK: Calendar

    /// Read only while the user has the widget, and at most once a minute.
    private func followCalendar() {
        guard !isStopped, shows(.meeting) || showsInMenuBar(.meeting) else { return leaveCalendar() }
        let time = now()
        let isOver = meeting.map { $0.end <= time } ?? false
        if isOver || time.timeIntervalSince(lastCalendar) >= Self.calendarEvery { readMeeting() }
    }

    func readMeeting() {
        let calendar = calendar ?? makeCalendar()
        self.calendar = calendar
        lastCalendar = now()
        let access = calendar.access
        if meetingAccess != access { meetingAccess = access }
        let next = access == .allowed ? calendar.next(at: now()) : nil
        if meeting != next { meeting = next }
    }

    private func leaveCalendar() {
        guard calendar != nil else { return }
        calendar = nil
        lastCalendar = .distantPast
        meeting = nil
        meetingAccess = .notAsked
    }

    /// Call only from a button.
    func askForCalendar() async {
        await calendar?.ask()
        guard !isStopped, calendar != nil else { return }
        readMeeting()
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

    func goOn(with timer: Countdown) {
        countdown = timer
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
