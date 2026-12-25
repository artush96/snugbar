import AppKit
import Observation
import SnugbarCore
import SwiftUI

/// Uses the space around the camera. Closed, it draws nothing new and waits for the pointer without any timer.
@MainActor
@Observable
final class Notch: Tool {
    private static let restBeforeOpening: TimeInterval = 0.2
    private static let restBeforeClosing: TimeInterval = 0.3

    private(set) var isOpen = false
    private(set) var shelf = Shelf()
    private(set) var countdown = Countdown()
    /// Nil while the clipboard history is off.
    private(set) var copies: [Clip]?
    private(set) var meeting: Meeting?
    private(set) var meetingAccess = MeetingAccess.notAsked
    /// A file is held over it.
    private(set) var isTarget = false
    private(set) var battery: Battery?
    /// There is a screen where it can be.
    private(set) var hasPlace = false
    /// The screen where it is open.
    private(set) var openPlace: NotchPlace?
    var card = NotchCard.shelf {
        didSet { if card != oldValue, isOpen { cardChanged(from: oldValue) } }
    }

    @ObservationIgnored let settings: ConfigStore
    @ObservationIgnored private(set) weak var tools: ToolHost?
    @ObservationIgnored private let meetings: any MeetingReading
    @ObservationIgnored private let power: any PowerReading
    @ObservationIgnored private let file: URL
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let showsWindow: Bool
    @ObservationIgnored private let ring: () -> Void
    @ObservationIgnored private let message = MessagePanel()
    @ObservationIgnored private var spots: [Spot] = []
    @ObservationIgnored private var body: NotchPanel?
    @ObservationIgnored private var openSpot: Spot?
    @ObservationIgnored private var opening: Timer?
    @ObservationIgnored private var closing: Timer?
    @ObservationIgnored private var ending: Timer?
    @ObservationIgnored private var emptying: Timer?
    @ObservationIgnored private var listeners: [(NotificationCenter, any NSObjectProtocol)] = []
    @ObservationIgnored private var viewsStats = false
    @ObservationIgnored private var listensToPower = false
    @ObservationIgnored private var isStopped = false
    @ObservationIgnored private var shown: NotchSettings?
    @ObservationIgnored var isSuspended = false

    /// One screen.
    @MainActor
    private final class Spot {
        let place: NotchPlace
        let panel: NotchPanel
        let signs: NotchPanel

        init(place: NotchPlace, panel: NotchPanel, signs: NotchPanel) {
            self.place = place
            self.panel = panel
            self.signs = signs
        }
    }

    init(
        settings: ConfigStore, tools: ToolHost?, meetings: any MeetingReading = CalendarMeetings(),
        power: any PowerReading = PowerReader(),
        folder: URL = ConfigStore.defaultFile.deletingLastPathComponent().appending(path: "Notch"),
        now: @escaping () -> Date = { .now }, showsWindow: Bool = true,
        ring: @escaping () -> Void = { NSSound(named: "Glass")?.play() }
    ) {
        self.settings = settings
        self.tools = tools
        self.meetings = meetings
        self.power = power
        file = folder.appending(path: "shelf.json")
        self.now = now
        self.showsWindow = showsWindow
        self.ring = ring
        if let data = try? Data(contentsOf: file),
            let saved = try? JSONDecoder().decode(Shelf.self, from: data)
        {
            shelf = saved
        }
        let workspace = NSWorkspace.shared.notificationCenter
        listen(.default, NSApplication.didChangeScreenParametersNotification) { $0.placeAll() }
        listen(workspace, NSWorkspace.activeSpaceDidChangeNotification) { $0.spaceChanged() }
        // A timer stands still while the Mac sleeps.
        listen(workspace, NSWorkspace.didWakeNotification) {
            $0.checkCountdown()
            $0.emptyShelf()
        }
        followSigns()
    }

    private func listen(
        _ center: NotificationCenter, _ name: Notification.Name, _ act: @escaping @MainActor (Notch) -> Void
    ) {
        let listener = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { act(self) } }
        }
        listeners.append((center, listener))
    }

    private var options: NotchSettings { settings.settings.notch }

    func run(_ action: ToolAction) throws(ActionFailure) {}

    func settingsChanged() {
        guard shown != options else { return }
        shown = options
        if !options.cards.contains(card), let first = options.cards.first { card = first }
        if options.signs.contains(.charging) != listensToPower {
            listensToPower.toggle()
            power.stop()
            battery = listensToPower ? power.battery : nil
            if listensToPower {
                power.listen { [weak self] in
                    guard let self else { return }
                    self.battery = self.power.battery
                }
            }
        }
        emptyShelf()
        placeAll()
    }

    func handOver(to next: inout Handover) {
        if countdown.isRunning || countdown.isPaused { next.notchTimer = countdown }
        stop()
    }

    func stop() {
        isStopped = true
        close()
        for (center, listener) in listeners { center.removeObserver(listener) }
        listeners = []
        removeAll()
        body?.close()
        body = nil
        power.stop()
        for timer in [opening, ending, emptying] { timer?.invalidate() }
        (opening, ending, emptying) = (nil, nil, nil)
        message.close()
    }

    func forget() { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }

    // MARK: Place

    static func place(on screen: NSScreen, pill: CGSize?) -> NotchPlace? {
        let inset = screen.safeAreaInsets.top
        return NotchPlace(
            screen: screen.frame, bar: inset > 0 ? inset : screen.frame.maxY - screen.visibleFrame.maxY,
            left: screen.auxiliaryTopLeftArea, right: screen.auxiliaryTopRightArea, pill: pill)
    }

    private func removeAll() {
        for spot in spots {
            spot.panel.close()
            spot.signs.close()
        }
        spots = []
    }

    private func placeAll() {
        guard !isStopped else { return }
        close()
        removeAll()
        let pill = options.showsOnOthers ? Theme.Size.notchPill : nil
        let places = NSScreen.screens.compactMap { screen in
            Self.place(on: screen, pill: pill).map { (screen, $0) }
        }
        hasPlace = !places.isEmpty
        guard showsWindow else { return }
        for (screen, place) in places
        where !options.hidesInFullScreen || !Self.isFullScreen(screen) {
            let panel = NotchPanel(sharesScreen: !options.hidesInScreenshots)
            let signs = NotchPanel(sharesScreen: !options.hidesInScreenshots)
            signs.ignoresMouseEvents = true
            let spot = Spot(place: place, panel: panel, signs: signs)
            let view = NotchDropView(content: LiveNotchNeck(notch: self, place: place))
            connect(view, to: spot)
            view.onClick = { [weak self, weak spot] in if let spot { self?.open(spot) } }
            panel.contentView = view
            panel.setFrame(place.closed, display: true)
            panel.orderFrontRegardless()
            spots.append(spot)
        }
        placeSigns()
    }

    private func connect(_ view: NotchDropView, to spot: Spot) {
        view.onEnter = { [weak self, weak spot] in if let spot { self?.pointerEntered(spot) } }
        view.onExit = { [weak self] in self?.pointerLeft() }
        view.onDrag = { [weak self, weak spot] isOver in
            guard let self, let spot else { return }
            self.isTarget = isOver
            guard isOver else { return self.pointerLeft() }
            if self.options.cards.contains(.shelf) { self.card = .shelf }
            self.open(spot)
        }
        view.onDrop = { [weak self] in self?.add($0) }
    }

    private func spaceChanged() {
        guard options.hidesInFullScreen, showsWindow else { return }
        placeAll()
        // The menu bar goes a moment later.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            self?.placeAll()
        }
    }

    /// Without a menu bar on it, a screen shows an app in full screen.
    private static func isFullScreen(_ screen: NSScreen) -> Bool {
        guard !UserDefaults.standard.bool(forKey: "_HIHideMenuBar"),
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32,
            let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
        else { return false }
        let frame = CGDisplayBounds(number)
        return !windows.contains { window in
            guard window[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.mainMenuWindow)),
                let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                let rect = CGRect(dictionaryRepresentation: bounds)
            else { return false }
            return rect.width == frame.width && rect.origin == frame.origin
        }
    }

    // MARK: Opening

    private func later(_ seconds: TimeInterval, _ act: @escaping @MainActor (Notch) -> Void) -> Timer {
        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { if let self { act(self) } }
        }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    private func pointerEntered(_ spot: Spot) {
        closing?.invalidate()
        closing = nil
        guard !isOpen, options.opensByResting else { return }
        opening?.invalidate()
        opening = later(Self.restBeforeOpening) { [weak spot] in if let spot { $0.open(spot) } }
    }

    private func pointerLeft() {
        opening?.invalidate()
        opening = nil
        guard isOpen else { return }
        closing?.invalidate()
        closing = later(Self.restBeforeClosing) { notch in
            let pointer = NSEvent.mouseLocation
            let isOver = [notch.body?.frame, notch.openSpot?.place.closed].compactMap(\.self)
                .contains { $0.insetBy(dx: -1, dy: -1).contains(pointer) }
            // A file being dragged out needs the window until it is let go.
            if NSEvent.pressedMouseButtons != 0 { return notch.pointerLeft() }
            if !isOver { notch.close() }
        }
    }

    private func open(_ spot: Spot) {
        opening?.invalidate()
        opening = nil
        guard !isOpen, !isStopped else { return }
        openSpot = spot
        let body = body ?? NotchPanel(sharesScreen: true)
        self.body = body
        body.sharingType = options.hidesInScreenshots ? .none : .readOnly
        let view = NotchDropView(content: NotchView(notch: self))
        connect(view, to: spot)
        body.contentView = view
        body.setFrame(spot.place.opened(Theme.Size.notchBody(card)), display: true)
        body.orderFrontRegardless()
        openPlace = spot.place
        if spot.place.hasNotch {
            // Room for the curves to both sides.
            spot.panel.setFrame(
                spot.place.closed.insetBy(dx: -Theme.Radius.notch, dy: 0), display: true)
        }
        setOpen()
        placeSigns()
    }

    /// Also used by tests, which have no window.
    func setOpen() {
        guard !isOpen else { return }
        isOpen = true
        shelf.forget(after: options.emptiesShelfAfter, now: now())
        cardChanged(from: nil)
    }

    func close() {
        closing?.invalidate()
        closing = nil
        guard isOpen else { return }
        isOpen = false
        isTarget = false
        watchStats(false)
        copies = nil
        meeting = nil
        if let openSpot { openSpot.panel.setFrame(openSpot.place.closed, display: true) }
        openSpot = nil
        openPlace = nil
        placeSigns()
        body?.orderOut(nil)
        // Its cards go, and with them everything they show.
        body?.contentView = nil
    }

    private func cardChanged(from old: NotchCard?) {
        if let openSpot { body?.setFrame(openSpot.place.opened(Theme.Size.notchBody(card)), display: true) }
        watchStats(card == .stats)
        switch card {
        case .copies: Task { await loadCopies() }
        case .meeting: readMeeting()
        case .shelf, .timer, .controls, .stats: break
        }
    }

    private func watchStats(_ isOn: Bool) {
        guard viewsStats != isOn, let stats = tools?.stats else {
            if !isOn { viewsStats = false }
            return
        }
        viewsStats = isOn
        stats.setOpen(isOn)
    }

    // MARK: Shelf

    func add(_ files: [URL]) {
        isTarget = false
        shelf.add(files.map { $0.path(percentEncoded: false) }, at: now())
        shelfChanged()
    }

    func removeFromShelf(_ path: String) {
        shelf.remove(path)
        shelfChanged()
    }

    func clearShelf() {
        shelf.clear()
        shelfChanged()
    }

    private func emptyShelf() {
        let before = shelf
        shelf.forget(after: options.emptiesShelfAfter, now: now())
        if shelf != before { shelfChanged() } else { emptyLater() }
    }

    private func shelfChanged() {
        if shelf.items.isEmpty {
            try? FileManager.default.removeItem(at: file)
        } else {
            do {
                try Files.writePrivately(JSONEncoder().encode(shelf), to: file)
            } catch {
                Log.config.error("The shelf was not saved: \(error.localizedDescription, privacy: .private)")
            }
        }
        emptyLater()
    }

    private func emptyLater() {
        emptying?.invalidate()
        emptying = shelf.due(after: options.emptiesShelfAfter).map { due in
            later(max(due.timeIntervalSince(now()), 1)) { $0.emptyShelf() }
        }
    }

    // MARK: Copies

    private func loadCopies() async {
        let found = await tools?.copies?.recentCopies()
        guard isOpen, card == .copies else { return }
        copies = found
    }

    func use(_ clip: Clip) {
        close()
        Task { [tools] in await tools?.copies?.use(clip) }
    }

    // MARK: Timer

    func startCountdown(minutes: Int) {
        countdown.start(minutes: minutes, at: now())
        checkCountdown()
    }

    func toggleCountdown() {
        countdown.isRunning ? countdown.pause(at: now()) : countdown.resume(at: now())
        checkCountdown()
    }

    func cancelCountdown() {
        countdown.cancel()
        checkCountdown()
    }

    /// Ends it when it is time to, otherwise waits for the end.
    func checkCountdown() {
        ending?.invalidate()
        ending = nil
        guard let end = countdown.end else { return }
        let left = end.timeIntervalSince(now())
        guard left <= 0 else {
            ending = later(left) { $0.checkCountdown() }
            return
        }
        countdown.cancel()
        ring()
        if showsWindow { message.show(Strings.timerDone, symbol: "timer", seconds: 8) }
    }

    // MARK: Meeting

    func goOn(with timer: Countdown) {
        countdown = timer
        checkCountdown()
    }

    private func readMeeting() {
        meetingAccess = meetings.access
        meeting = meetings.next(at: now())
    }

    /// Call only from a button.
    func askForCalendar() async {
        await meetings.ask()
        readMeeting()
    }

    // MARK: Signs

    var signs: [NotchSign] {
        NotchSign.allCases.filter { sign in
            guard options.signs.contains(sign) else { return false }
            return switch sign {
            case .timer: countdown.isRunning
            case .muted: tools?.micMute?.isMuted == true
            case .awake: tools?.awake?.isAwake == true
            case .recording: tools?.keys?.isRecording == true || tools?.watch?.current.isEmpty == false
            case .charging: battery?.isPluggedIn == true
            }
        }
    }

    private func followSigns() {
        guard !isStopped else { return }
        withObservationTracking {
            _ = (signs, countdown)
        } onChange: { [weak self] in
            Task { @MainActor in self?.followSigns() }
        }
        placeSigns()
    }

    private func placeSigns() {
        let signs = signs
        for spot in spots where spot.place.hasNotch {
            // Open, they would push the shape to one side.
            guard !signs.isEmpty, spot !== openSpot else {
                spot.signs.orderOut(nil)
                spot.signs.contentView = nil
                continue
            }
            let view = NSHostingView(rootView: NotchSigns(signs: signs, end: countdown.end))
            let width = view.fittingSize.width
            spot.signs.contentView = view
            spot.signs.setFrame(spot.place.signs(width: width), display: true)
            spot.signs.orderFrontRegardless()
        }
    }
}

/// Above the menu bar, and never with the keyboard.
final class NotchPanel: NSPanel {
    init(sharesScreen: Bool) {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        sharingType = sharesScreen ? .readOnly : .none
    }

    override var canBecomeKey: Bool { false }
    /// macOS would push it out of the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Sees the pointer and takes files, also while another app is in front.
final class NotchDropView: NSView {
    var onEnter: () -> Void = {}
    var onExit: () -> Void = {}
    var onClick: (() -> Void)?
    var onDrag: (Bool) -> Void = { _ in }
    var onDrop: ([URL]) -> Void = { _ in }

    init(content: some View) {
        super.init(frame: .zero)
        let host = NSHostingView(rootView: content)
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        registerForDraggedTypes([.fileURL])
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // The closed one has nothing to click but itself.
        onClick == nil ? super.hitTest(point) : frame.contains(point) ? self : nil
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { onEnter() }
    override func mouseExited(with event: NSEvent) { onExit() }
    override func mouseUp(with event: NSEvent) { onClick?() }

    private func files(_ info: any NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        // Not a file that just left the shelf.
        guard sender.draggingSource == nil, !files(sender).isEmpty else { return [] }
        onDrag(true)
        return .link
    }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        sender.draggingSource == nil ? .link : []
    }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { onDrag(false) }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let files = files(sender)
        onDrop(files)
        return !files.isEmpty
    }
}
