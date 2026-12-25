import AppKit
import SnugbarCore
import SwiftUI

/// What was clicked: something in the Dock, or its icon in the menu bar.
@MainActor
enum DockAnchor {
    case dock(DockPlace)
    case menuBar(NSStatusBarButton)
}

/// The windows of the Dock on one screen: the Dock itself, the name above an icon, and a thin edge that waits while the Dock is away.
/// At rest the first one is only as large as the glass, so it never takes a click meant for something else.
@MainActor
final class DockWindow {
    private static let edge: CGFloat = 3
    /// How far from the edge an icon must be let go to be taken out.
    static let far: CGFloat = 90
    private static let mostInList = 40
    private static let mostInGrid = 60

    private unowned let dock: Dock
    private unowned let place: DockPlace
    private let panel = DockPanel()
    private let edgePanel = DockPanel()
    private let label = DockPanel()
    private var isShown = false
    private var following: Timer?
    private var labelled: String?
    private var card: DockPanel?
    /// Of the folder that is open.
    private var unfolding: DockUnfolding?
    /// Whose card is open.
    private var cardOf: String?
    private var clicks: [Any] = []
    private static let previewWait: Duration = .milliseconds(450)
    private var previews: DockPanel?
    /// Whose windows are shown, or will be when the pointer stays.
    private var previewOf: String?
    private var previewing: Task<Void, Never>?
    /// It was clicked, so its windows don't come again until the pointer was elsewhere.
    private var quietTile: String?
    /// Of the icon in the menu bar whose card is open. Its own click closes the card.
    private weak var anchorWindow: NSWindow?
    private var isClosed = false

    init(dock: Dock, place: DockPlace) {
        self.dock = dock
        self.place = place
        panel.contentView = DockHost(dock: dock, place: place, window: self)
        let edge = DockWaiter { [weak self] in self?.pointerMoved() }
        edgePanel.contentView = edge
        // Fully clear windows don't see the pointer.
        edgePanel.backgroundColor = NSColor(white: 0, alpha: 0.01)
        label.ignoresMouseEvents = true
    }

    func close() {
        isClosed = true
        closePreviews()
        closeCard()
        following?.invalidate()
        following = nil
        // A fade that is cut off would hold its window.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.animator().alphaValue = 0
        }
        for panel in [panel, edgePanel, label] {
            panel.orderOut(nil)
            // AppKit can hold a closed window for a while. It must not hold the Dock with it.
            panel.contentView = nil
            panel.close()
        }
    }

    // MARK: Place

    private var geometry: DockGeometry { place.geometry }
    /// From the edge to the inner side of the glass.
    private var glassEnd: CGFloat { DockView.below + DockView.barHeight(place.layout.icon) }

    private func area(isRaised: Bool) -> CGRect {
        let rest = place.layout(pointer: nil)
        var length = rest.width + 2 * DockView.below
        var depth = DockView.barHeight(rest.icon) + 2 * DockView.below
        if isRaised {
            if dock.options.hover == .grow { length += rest.icon * 2 }
            depth += place.dragged != nil ? Self.far : max(rest.icon * DockLayout.growth, DockView.rise * 2)
        }
        return geometry.rect(along: -length / 2, length: length, depth: depth)
    }

    /// Where the Dock lies when nothing happens.
    var restArea: CGRect { area(isRaised: false) }

    func update() {
        let isRaised = place.pointer != nil || place.dragged != nil || !dock.starting.isEmpty
        let frame = area(isRaised: isRaised)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if place.isShown != isShown || (!panel.isVisible && !edgePanel.isVisible) {
            isShown = place.isShown
            isShown ? show() : hide()
        }
        if !isShown {
            edgePanel.setFrame(
                geometry.side.isUpright
                    ? CGRect(
                        x: geometry.side == .left ? frame.minX : frame.maxX - Self.edge, y: frame.minY,
                        width: Self.edge, height: frame.height)
                    : CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: Self.edge),
                display: true)
        }
        updatePreviews()
        updateLabel()
        follow()
        // Its widget was taken out, or its tool was turned off.
        if let cardOf, !(dock.tiles + dock.barTiles).contains(where: { $0.id == cardOf }) { closeCard() }
    }

    private var fade: TimeInterval { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18 }

    private func show() {
        edgePanel.orderOut(nil)
        if !panel.isVisible { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = fade
            panel.animator().alphaValue = 1
        }
    }

    private func hide() {
        edgePanel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = fade
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                // It can have come back in the meantime.
                if let self, !self.isShown { self.panel.orderOut(nil) }
            }
        }
    }

    private func updateLabel() {
        guard isShown, card == nil, previews == nil,
            let index = place.landing.map({ place.layout.index(at: $0.at) }) ?? place.hovered,
            dock.tiles.indices.contains(index)
        else {
            labelled = nil
            return label.orderOut(nil)
        }
        let tile = dock.tiles[index]
        let name = place.landing?.title ?? DockPictures.name(of: tile)
        guard !name.isEmpty else {
            labelled = nil
            return label.orderOut(nil)
        }
        if labelled != name {
            labelled = name
            let view = NSHostingView(rootView: DockLabel(text: name))
            label.contentView = view
            label.setContentSize(view.fittingSize)
        }
        let slot = place.layout.slots[index]
        let isWidget = tile.isWidget
        let lift =
            isWidget
            ? 0
            : dock.options.hover == .rise
                ? DockView.rise
                : dock.options.hover == .grow ? slot.width - place.layout.icon : 0
        label.setFrameOrigin(
            geometry.rect(of: label.frame.size, beside: slot.middle, away: glassEnd + max(lift, 0)).origin)
        label.orderFrontRegardless()
    }

    // MARK: Pointer

    /// macOS doesn't always say that the pointer left, for example when a window jumps in between.
    private func follow() {
        guard place.isWanted != (following != nil) else { return }
        following?.invalidate()
        following = nil
        guard place.isWanted else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPointer() }
        }
        RunLoop.main.add(timer, forMode: .common)
        following = timer
    }

    func checkPointer() {
        let pointer = dock.mouse()
        // The windows above an icon belong to the Dock.
        guard !panel.frame.contains(pointer), previews?.frame.contains(pointer) != true else { return }
        place.point(at: nil)
    }

    func pointerMoved() {
        let pointer = dock.mouse()
        guard panel.frame.contains(pointer) else { return place.point(at: nil) }
        place.point(at: geometry.along(pointer))
    }

    // MARK: Previews

    private func updatePreviews() {
        let tile = place.hoveredTile
        if tile?.id != quietTile { quietTile = nil }
        guard let tile, isShown, card == nil, quietTile == nil, place.landing == nil, tile.kind == .app,
            tile.isRunning,
            dock.options.showsPreviews
        else { return closePreviews() }
        guard previewOf != tile.id else { return }
        // From one icon to the next it goes without waiting.
        let waits = previews == nil
        previewing?.cancel()
        previewOf = tile.id
        previewing = Task { [weak self] in
            if waits { try? await Task.sleep(for: Self.previewWait) }
            guard !Task.isCancelled else { return }
            await self?.loadPreviews(tile)
        }
    }

    private func loadPreviews(_ tile: DockTile) async {
        let windows = await dock.windows(of: tile)
        guard !Task.isCancelled, !isClosed, previewOf == tile.id else { return }
        guard !windows.isEmpty else {
            previews?.close()
            previews = nil
            return updateLabel()
        }
        showPreviews(windows, tile)
        await dock.takePictures(of: windows, app: tile.path)
    }

    private func showPreviews(_ windows: [AppWindow], _ tile: DockTile) {
        guard let index = dock.tiles.firstIndex(where: { $0.id == tile.id }) else { return }
        let host = FirstClickView(
            rootView: AnyView(
                DockPreviews(
                    dock: dock, windows: windows, room: geometry.length - 4 * Theme.Space.large,
                    isUpright: geometry.side.isUpright,
                    choose: { [weak self] window in
                        self?.quietPreviews(tile.id)
                        self?.dock.bringUp(window)
                    },
                    end: { [weak self] window in
                        guard let self else { return }
                        self.previewing?.cancel()
                        self.previewing = Task { [weak self] in
                            await self?.dock.end(window)
                            guard !Task.isCancelled else { return }
                            await self?.loadPreviews(tile)
                        }
                    })))
        host.sizingOptions = .intrinsicContentSize
        let size = host.fittingSize
        let shown = previews ?? DockPanel()
        shown.contentView = host
        shown.setFrame(
            geometry.rect(
                of: size, beside: place.layout.slots[index].middle, away: glassEnd + lift(place.layout.icon)),
            display: true)
        shown.level = .popUpMenu
        shown.orderFrontRegardless()
        previews = shown
        updateLabel()
    }

    /// Room for the icon under the pointer.
    private func lift(_ icon: CGFloat) -> CGFloat {
        switch dock.options.hover {
        case .rise: DockView.rise
        case .grow: icon * DockLayout.growth
        case .none: 0
        }
    }

    /// Until the pointer was on another icon.
    func quietPreviews(_ tile: String?) {
        quietTile = tile
        closePreviews()
    }

    private func closePreviews() {
        previewing?.cancel()
        previewing = nil
        previewOf = nil
        guard let previews else { return }
        self.previews = nil
        previews.orderOut(nil)
        previews.contentView = nil
        previews.close()
        // The pointer may have been over the windows and not over the Dock.
        checkPointer()
    }

    // MARK: Cards

    /// Above an icon of the Dock or below one of the menu bar, and never outside of the screen.
    private func open(_ view: some View, for tile: DockTile, from anchor: DockAnchor?, isFan: Bool = false) {
        closeCard()
        closePreviews()
        let host = FirstClickView(rootView: AnyView(view))
        // Its window is resized here and not by AppKit, which would keep the upper side.
        host.sizingOptions = .intrinsicContentSize
        let size = host.fittingSize
        let panel = DockPanel(takesKeys: true)
        panel.onEscape = { [weak self] in self?.closeCard() }
        panel.contentView = host
        // The side at the icon stays where it is, also when the card grows.
        let frame: (CGSize) -> CGRect
        if case .menuBar(let button) = anchor {
            let icon = button.window?.convertToScreen(button.convert(button.bounds, to: nil)) ?? .zero
            let area = button.window?.screen?.visibleFrame ?? geometry.area
            anchorWindow = button.window
            frame = { size in
                DockGeometry.keep(
                    CGRect(
                        x: icon.midX - size.width / 2, y: icon.minY - size.height, width: size.width,
                        height: size.height), in: area)
            }
        } else {
            let index = dock.tiles.firstIndex { $0.id == tile.id }
            let middle = index.map { place.layout.slots[$0].middle } ?? 0
            frame = { [geometry, glassEnd] size in
                // The pictures of a fan stand right over the folder.
                let lean =
                    isFan ? DockFolderCard.lean(size.height) + DockFolderCard.side / 2 - size.width / 2 : 0
                return geometry.rect(of: size, beside: middle + lean, away: glassEnd)
            }
        }
        panel.setFrame(frame(size), display: true)
        panel.level = .popUpMenu
        panel.orderFrontRegardless()
        panel.makeKey()
        host.onResize = { [weak panel, weak host] in
            guard let panel, let size = host?.fittingSize, size.height > 0 else { return }
            if frame(size) != panel.frame { panel.setFrame(frame(size), display: true) }
        }
        card = panel
        cardOf = tile.id
        place.isHeld = true
        label.orderOut(nil)
        // A click anywhere else closes it.
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        if let other = NSEvent.addGlobalMonitorForEvents(
            matching: mask, handler: { [weak self] _ in MainActor.assumeIsolated { self?.closeCard() } })
        {
            clicks.append(other)
        }
        if let own = NSEvent.addLocalMonitorForEvents(
            matching: mask,
            handler: { [weak self] event in
                MainActor.assumeIsolated {
                    if let self, event.window !== self.card, event.window !== self.panel,
                        self.anchorWindow == nil || event.window !== self.anchorWindow
                    {
                        self.closeCard()
                    }
                }
                return event
            })
        {
            clicks.append(own)
        }
    }

    func closeCard(unlessOf tile: DockTile?) { if tile == nil || tile?.id != cardOf { closeCard() } }

    func closeCard() {
        anchorWindow = nil
        for monitor in clicks { NSEvent.removeMonitor(monitor) }
        clicks = []
        guard let card else { return }
        self.card = nil
        cardOf = nil
        func remove() {
            card.orderOut(nil)
            // What it shows ends with it.
            card.contentView = nil
            card.close()
        }
        if let unfolding, !isClosed, fade > 0 {
            unfolding.isOpen = false
            card.ignoresMouseEvents = true
            Task {
                try? await Task.sleep(for: .seconds(DockUnfolding.duration))
                remove()
            }
        } else {
            remove()
        }
        unfolding = nil
        place.isHeld = false
        checkPointer()
    }

    func showCard(_ tile: DockTile, from anchor: DockAnchor?) {
        guard case .widget(let widget) = tile.kind else { return }
        // A second click closes it.
        guard cardOf != tile.id else { return closeCard() }
        guard widget != .mirror else { return dock.click(tile) }
        open(DockCard(dock: dock, widget: widget), for: tile, from: anchor)
    }

    func showFolder(_ tile: DockTile, from anchor: DockAnchor?) {
        guard cardOf != tile.id else { return closeCard() }
        closeCard()
        let look =
            tile.place.flatMap { dock.items.indices.contains($0) ? dock.items[$0].folder : nil }
            ?? DockFolder()
        Task { [weak self] in
            let most = look.view == .list ? Self.mostInList : Self.mostInGrid
            let content = await DockFiles.read(tile.path, order: look.order, most: most)
            guard let self, !self.isClosed else { return }
            guard let content else { return self.showList(nil, tile, anchor) }
            var view = look.view.real(for: content.count)
            if content.files.isEmpty { view = .grid }
            // A fan stands on the Dock. From the menu bar it would hang, and from a side it would lie.
            if case .menuBar = anchor, view == .fan { view = .grid }
            if geometry.side.isUpright, view == .fan { view = .grid }
            guard view != .list else { return self.showList(content, tile, anchor) }
            let shown =
                view == .fan
                ? DockFiles.Content(
                    files: Array(content.files.prefix(DockFolder.mostInFan)), count: content.count) : content
            let unfolding = DockUnfolding(isOpen: self.fade == 0)
            self.open(
                DockFolderCard(
                    title: DockPictures.name(of: tile), content: shown, view: view, unfolding: unfolding,
                    origin: self.origin(from: anchor),
                    read: { await DockFiles.read(Files.plain($0), order: look.order, most: most) },
                    openFinder: { [weak self] folder in
                        self?.closeCard()
                        NSWorkspace.shared.open(folder ?? URL(filePath: tile.path))
                    }, close: { [weak self] in self?.closeCard() }),
                for: tile, from: anchor, isFan: view == .fan)
            self.unfolding = unfolding
        }
    }

    /// The side of a card that lies at its icon.
    private func origin(from anchor: DockAnchor?) -> UnitPoint {
        if case .menuBar = anchor { return .top }
        return switch geometry.side {
        case .bottom: .bottom
        case .left: .leading
        case .right: .trailing
        }
    }

    private func showList(_ content: DockFiles.Content?, _ tile: DockTile, _ anchor: DockAnchor?) {
        let menu = NSMenu()
        let order = tile.place.flatMap {
            dock.items.indices.contains($0) ? dock.items[$0].folder?.order : nil
        }
        menu.add(content?.files ?? [], order: order ?? .added)
        if menu.items.isEmpty {
            menu.addItem(
                withTitle: content == nil ? Strings.dockNoFolder : Strings.dockEmptyFolder, action: nil,
                keyEquivalent: "")
        }
        menu.addItem(.separator())
        menu.add(Strings.dockOpenInFinder) { NSWorkspace.shared.open(URL(filePath: tile.path)) }
        show(menu, over: tile, from: anchor)
    }

    // MARK: Menus

    private func show(_ menu: NSMenu, over tile: DockTile, from anchor: DockAnchor?) {
        closeCard()
        quietPreviews(tile.id)
        switch anchor {
        case .menuBar(let button):
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 5), in: button)
        case .dock, nil:
            guard let index = dock.tiles.firstIndex(where: { $0.id == tile.id }) else { return }
            show(menu, at: place.layout.slots[index].start)
        }
    }

    /// - Parameter x: from the middle of the Dock.
    private func show(_ menu: NSMenu, at x: CGFloat) {
        guard let view = panel.contentView else { return }
        let size = menu.size
        let area = geometry.rect(
            along: x, length: geometry.side.isUpright ? size.height : size.width, away: glassEnd,
            depth: geometry.side.isUpright ? size.width : size.height)
        // macOS wants the upper left corner.
        let corner = panel.convertPoint(fromScreen: NSPoint(x: area.minX, y: area.maxY))
        menu.popUp(positioning: nil, at: view.convert(corner, from: nil), in: view)
    }

    /// On an empty piece of glass there is only one thing to do with it.
    func showBarMenu(_ bar: DockLayout.Bar) {
        let menu = NSMenu()
        let splits = [bar.tiles.lowerBound - 1, bar.tiles.upperBound]
        guard bar.tiles.isEmpty,
            let place = splits.lazy.compactMap({ [dock] in
                dock.tiles.indices.contains($0) && dock.tiles[$0].kind == .split ? dock.tiles[$0].place : nil
            }).first
        else { return }
        menu.add(Strings.dockJoin) { [dock] in dock.remove(at: place) }
        show(menu, at: bar.slot.start)
    }

    func showMenu(_ tile: DockTile, from anchor: DockAnchor?) {
        let menu = NSMenu()
        addOpening(tile, to: menu, from: anchor)
        let programs = tile.kind == .app ? running(tile) : []
        if !programs.isEmpty {
            menu.addItem(.separator())
            menu.add(Strings.dockHideApp) { for program in programs { program.hide() } }
            if tile.id != DockTile.finder {
                menu.add(Strings.dockQuitApp) { for program in programs { program.terminate() } }
            }
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        if let place = tile.place, dock.items.indices.contains(place) {
            addKeeping(dock.items[place], at: place, to: menu)
        } else if tile.kind == .app {
            menu.add(Strings.dockKeep) { [dock] in
                dock.keep(DockItem(.app, path: tile.path, bundleID: tile.bundleID))
            }
        }
        menu.addItem(.separator())
        menu.add(Strings.dockSettings) { [dock] in dock.openSettings() }
        show(menu, over: tile, from: anchor)
    }

    private func running(_ tile: DockTile) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.bundleURL.map(Files.plain) == tile.path
                || ($0.bundleIdentifier != nil && $0.bundleIdentifier == tile.bundleID)
        }
    }

    private func addOpening(_ tile: DockTile, to menu: NSMenu, from anchor: DockAnchor?) {
        switch tile.kind {
        case .app:
            menu.add(Strings.dockOpen) { [dock] in dock.click(tile) }
            menu.add(Strings.dockShow) { [dock] in dock.click(tile, reveals: true) }
        case .folder:
            menu.add(Strings.dockOpenInFinder) { NSWorkspace.shared.open(URL(filePath: tile.path)) }
            if let last = dock.lastDrop(in: tile) {
                menu.add(Strings.dockPutBack(last)) { [dock] in Task { await dock.putBackDrop(in: tile) } }
            }
        case .trash:
            menu.add(Strings.dockOpen) { [dock] in dock.click(tile) }
            if let last = dock.removed.groups.first {
                menu.add(Strings.dockPutBack(last.title)) { [dock] in dock.putBackLast() }
            }
            menu.addItem(.separator())
            menu.add(Strings.dockEmptyTrash + "…") { [dock] in dock.askToEmptyTrash() }.isEnabled =
                dock.isTrashFull
            menu.autoenablesItems = false
        case .widget(let widget) where widget != .mirror:
            menu.add(Strings.dockOpenCard) { [dock] in dock.showCard(tile, from: anchor) }
        case .window(let id):
            guard let window = dock.window(id) else { return }
            menu.add(Strings.dockOpen) { [dock] in dock.bringUp(window) }
            menu.add(Strings.dockCloseWindow) { [dock] in Task { await dock.end(window) } }
        case .widget, .space, .line, .split: break
        }
    }

    /// Everything about where an item is and how it looks.
    private func addKeeping(_ item: DockItem, at place: Int, to menu: NSMenu) {
        if item.kind == .folder {
            let look = item.folder ?? DockFolder()
            menu.choice(Strings.dockSort, DockFolder.Order.allCases, look.order, Strings.title(of:)) {
                [dock] order in
                dock.change(place) {
                    $0.folder = DockFolder(view: look.view, isStack: look.isStack, order: order)
                }
            }
            menu.choice(Strings.dockDisplay, [false, true], look.isStack, Strings.dockStack(_:)) {
                [dock] isStack in
                dock.change(place) {
                    $0.folder = DockFolder(view: look.view, isStack: isStack, order: look.order)
                }
            }
            menu.choice(Strings.dockView, DockFolder.View.allCases, look.view, Strings.title(of:)) {
                [dock] view in
                dock.change(place) {
                    $0.folder = DockFolder(view: view, isStack: look.isStack, order: look.order)
                }
            }
            menu.addItem(.separator())
        }
        if !item.kind.isGap {
            menu.choice(Strings.dockSpot, DockSpot.allCases, item.spot, Strings.title(of:)) { [dock] spot in
                dock.show(at: place, in: spot)
            }
        }
        if item.spot.isInDock {
            let adding = NSMenu()
            for (title, kind) in [
                (Strings.dockSplit, DockItem.Kind.split), (Strings.dockSpace, .space),
                (Strings.dockLine, .line),
            ] {
                adding.add(title) { [dock] in dock.add(DockItem(kind), before: place) }
            }
            menu.addItem(withTitle: Strings.dockAddBefore, action: nil, keyEquivalent: "").submenu = adding
            if let split = DockOrder.split(before: place, in: dock.items) {
                menu.add(Strings.dockJoin) { [dock] in dock.remove(at: split) }
            }
        }
        if item.canGo { menu.add(Strings.dockTakeOut) { [dock] in dock.remove(at: place) } }
    }
}

/// Takes the first click, also while another app is in front.
private final class FirstClickView: NSHostingView<AnyView> {
    /// The content became larger or smaller.
    var onResize: (() -> Void)?

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        // Not in the middle of a layout.
        Task { [weak self] in self?.onResize?() }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class DockPanel: NSPanel {
    private let takesKeys: Bool
    var onEscape: (() -> Void)?

    /// - Parameter takesKeys: for a card, so Escape closes it. The app in front stays in front.
    init(takesKeys: Bool = false) {
        self.takesKeys = takesKeys
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        // Between windows and menus, like the Dock of the Mac.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        animationBehavior = .none
        // Also in full screen, where the pointer at the edge has to find it.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { takesKeys }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
    override func sendEvent(_ event: NSEvent) {
        // A text field would offer words instead of closing.
        if event.type == .keyDown, event.keyCode == 53, let onEscape,
            (firstResponder as? NSTextView)?.hasMarkedText() != true
        {
            return onEscape()
        }
        super.sendEvent(event)
    }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Waits at the edge of the screen.
private final class DockWaiter: NSView {
    private let onEnter: () -> Void

    init(onEnter: @escaping () -> Void) {
        self.onEnter = onEnter
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL])
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }
    override func mouseEntered(with event: NSEvent) { onEnter() }
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        onEnter()
        return []
    }
}

/// Clicks, drags and files for the Dock, also while another app is in front.
final class DockHost: NSView {
    private let dock: Dock
    private let place: DockPlace
    private weak var owner: DockWindow?
    private static let holding: TimeInterval = 0.45
    private var pressed: (tile: DockTile, at: NSPoint)?
    private var hold: Timer?
    private var dragged: (number: Int, files: [URL])?
    private var looked: (at: CGFloat, offers: NSDragOperation, number: Int, answer: NSDragOperation)?

    init(dock: Dock, place: DockPlace, window: DockWindow) {
        self.dock = dock
        self.place = place
        owner = window
        super.init(frame: .zero)
        let host = NSHostingView(rootView: DockView(dock: dock, place: place))
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        registerForDraggedTypes([.fileURL])
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                owner: self))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { owner?.pointerMoved() }
    override func mouseMoved(with event: NSEvent) { owner?.pointerMoved() }
    override func mouseExited(with event: NSEvent) { owner?.checkPointer() }

    /// Along the edge.
    private func along(_ inWindow: NSPoint) -> CGFloat {
        place.geometry.along(window?.convertPoint(toScreen: inWindow) ?? .zero)
    }

    private func tile(at x: CGFloat) -> DockTile? {
        let index = place.layout.index(at: x)
        return index.flatMap { dock.tiles.indices.contains($0) ? dock.tiles[$0] : nil }
    }

    override func mouseDown(with event: NSEvent) {
        guard !event.modifierFlags.contains(.control) else { return rightMouseDown(with: event) }
        let x = along(event.locationInWindow)
        pressed = tile(at: x).map { ($0, NSEvent.mouseLocation) }
        owner?.closeCard(unlessOf: pressed?.tile)
        owner?.quietPreviews(pressed?.tile.id)
        endHold()
        place.press(pressed?.tile.id)
        guard let tile = pressed?.tile else { return }
        let timer = Timer(timeInterval: Self.holding, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.held(tile) }
        }
        RunLoop.main.add(timer, forMode: .common)
        hold = timer
    }

    private func endHold() {
        hold?.invalidate()
        hold = nil
    }

    /// Pressed without moving: the large view of a widget, and the menu of everything else.
    private func held(_ tile: DockTile) {
        guard place.dragged == nil, pressed?.tile.id == tile.id else { return }
        pressed = nil
        place.press(nil)
        tile.isWidget ? owner?.showCard(tile, from: .dock(place)) : owner?.showMenu(tile, from: .dock(place))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressed else { return }
        let now = NSEvent.mouseLocation
        guard place.dragged != nil || hypot(now.x - pressed.at.x, now.y - pressed.at.y) > 6 else { return }
        endHold()
        place.press(nil)
        owner?.closeCard()
        place.drag(
            pressed.tile.id, by: place.geometry.along(now) - place.geometry.along(pressed.at))
        owner?.update()
    }

    override func mouseUp(with event: NSEvent) {
        endHold()
        place.press(nil)
        guard let pressed else { return }
        self.pressed = nil
        if place.dragged != nil {
            let geometry = place.geometry
            place.drop(
                isFar: geometry.away(NSEvent.mouseLocation) - geometry.away(pressed.at) > DockWindow.far)
            owner?.pointerMoved()
        } else if tile(at: along(event.locationInWindow))?.id == pressed.tile.id {
            dock.click(pressed.tile, reveals: event.modifierFlags.contains(.command), from: .dock(place))
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let x = along(event.locationInWindow)
        if let tile = tile(at: x) {
            owner?.showMenu(tile, from: .dock(place))
        } else if let bar = place.layout.bar(at: x) {
            owner?.showBarMenu(bar)
        }
    }

    // MARK: Files

    /// Lets the pictures of the files glide into the icon, as in the Dock of the Mac.
    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard case .tile(let id) = drop(sender)?.target, let window,
            let index = dock.tiles.firstIndex(where: { $0.id == id }),
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        else { return true }
        let layout = place.layout
        let side = layout.icon * 0.3
        let target = place.geometry.rect(
            of: CGSize(width: side, height: side), beside: layout.slots[index].middle,
            away: DockView.below + DockLayout.padding + DockView.dotRoom + (layout.icon - side) / 2)
        let frame = convert(window.convertFromScreen(target), from: nil)
        sender.animatesToDestination = true
        sender.enumerateDraggingItems(options: [], for: self, classes: [NSURL.self], searchOptions: [:]) {
            item, _, _ in item.draggingFrame = frame
        }
        return true
    }

    private func files(_ info: any NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    private func drop(_ sender: any NSDraggingInfo) -> DockDrop? {
        // Read once for each drag: there can be thousands.
        if dragged?.number != sender.draggingSequenceNumber {
            dragged = (sender.draggingSequenceNumber, files(sender))
        }
        let x = along(sender.draggingLocation)
        return place.takes(
            dragged?.files ?? [], on: tile(at: x), at: x, offers: sender.draggingSourceOperationMask)
    }

    private func endDrop() {
        (dragged, looked) = (nil, nil)
        place.show(nil, at: 0)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let x = along(sender.draggingLocation)
        // Nothing new while the files are held still.
        if let last = looked, last.at == x, last.offers == sender.draggingSourceOperationMask,
            last.number == sender.draggingSequenceNumber
        {
            return last.answer
        }
        let drop = drop(sender)
        place.show(drop, at: x)
        owner?.pointerMoved()
        looked = (x, sender.draggingSourceOperationMask, sender.draggingSequenceNumber, drop?.operation ?? [])
        return drop?.operation ?? []
    }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        endDrop()
        owner?.checkPointer()
    }
    override func draggingEnded(_ sender: any NSDraggingInfo) {
        endDrop()
        owner?.checkPointer()
    }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let drop = drop(sender) else { return false }
        endDrop()
        drop.act()
        return true
    }
}

extension Dock {
    func openSettings() { tools?.openPage?(.dock) }
}

/// A line in a menu that runs a closure.
private final class ActionMenuItem: NSMenuItem {
    private let act: () -> Void
    init(_ title: String, _ act: @escaping () -> Void) {
        self.act = act
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }
    @available(*, unavailable) required init(coder: NSCoder) { fatalError("Not used") }
    @objc private func run() { act() }
}

/// The files of a folder, read when the user goes there.
private final class FolderMenu: NSMenu, NSMenuDelegate {
    private static let most = 40
    private let folder: URL
    private let order: DockFolder.Order

    init(_ folder: URL, order: DockFolder.Order) {
        self.folder = folder
        self.order = order
        super.init(title: "")
        delegate = self
    }
    @available(*, unavailable) required init(coder: NSCoder) { fatalError("Not used") }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard items.isEmpty else { return }
        let content = DockFiles.list(Files.plain(folder), order: order, most: Self.most)
        add(content?.files ?? [], order: order)
        if items.isEmpty {
            addItem(
                withTitle: content == nil ? Strings.dockNoFolder : Strings.dockEmptyFolder, action: nil,
                keyEquivalent: "")
        }
        addItem(.separator())
        add(Strings.dockOpenInFinder) { [folder] in NSWorkspace.shared.open(folder) }
    }
}

extension NSMenu {
    /// A folder opens to the side.
    fileprivate func add(_ files: [URL], order: DockFolder.Order) {
        for file in files {
            let item = add(DockFiles.name(of: file)) { NSWorkspace.shared.open(file) }
            let picture = NSWorkspace.shared.icon(forFile: file.path(percentEncoded: false))
            picture.size = NSSize(width: 18, height: 18)
            item.image = picture
            if DockFiles.isFolder(file) { item.submenu = FolderMenu(file, order: order) }
        }
    }

    @discardableResult
    fileprivate func add(_ title: String, _ act: @escaping () -> Void) -> NSMenuItem {
        let item = ActionMenuItem(title, act)
        addItem(item)
        return item
    }

    /// A submenu with a tick at the chosen one.
    fileprivate func choice<Value: Equatable>(
        _ title: String, _ values: [Value], _ chosen: Value, _ name: (Value) -> String,
        _ act: @escaping (Value) -> Void
    ) {
        let menu = NSMenu()
        for value in values { menu.add(name(value)) { act(value) }.state = value == chosen ? .on : .off }
        addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
    }
}
