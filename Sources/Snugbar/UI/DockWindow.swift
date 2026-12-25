import AppKit
import SnugbarCore
import SwiftUI

/// The windows of the Dock: the Dock itself, the name above an icon, and a thin edge that waits while the Dock is away.
/// At rest the first one is only as high as the glass, so it never takes a click meant for something else.
@MainActor
final class DockWindow {
    private static let edge: CGFloat = 3
    /// How far up an icon must be let go to be taken out.
    static let far: CGFloat = 90
    nonisolated private static let mostFiles = 25

    private unowned let dock: Dock
    private let panel = DockPanel()
    private let edgePanel = DockPanel()
    private let label = DockPanel()
    private var isShown = false
    private var following: Timer?
    private var labelled: String?

    init(dock: Dock) {
        self.dock = dock
        panel.contentView = DockHost(dock: dock, window: self)
        let edge = DockEdge { [weak self] in self?.pointerMoved() }
        edgePanel.contentView = edge
        // Fully clear windows don't see the pointer.
        edgePanel.backgroundColor = NSColor(white: 0, alpha: 0.01)
        label.ignoresMouseEvents = true
    }

    func close() {
        following?.invalidate()
        following = nil
        for panel in [panel, edgePanel, label] {
            panel.orderOut(nil)
            panel.close()
        }
    }

    // MARK: Place

    private var screen: NSScreen? { NSScreen.screens.first }
    private var floor: CGFloat { screen?.visibleFrame.minY ?? 0 }

    private func area(isRaised: Bool) -> CGRect {
        let middle = screen?.frame.midX ?? 0
        let rest = DockLayout(
            dock.tiles.map(\.kind), size: dock.options.size, room: dock.room, hover: dock.options.hover,
            pointer: nil)
        var width = rest.width + 2 * DockView.below
        var height = DockView.barHeight(rest.icon) + 2 * DockView.below
        if isRaised {
            if dock.options.hover == .grow { width += rest.icon * 2 }
            height += dock.dragged != nil ? Self.far : max(rest.icon * DockLayout.growth, DockView.rise * 2)
        }
        return CGRect(x: middle - width / 2, y: floor, width: width, height: height)
    }

    /// Where the Dock lies when nothing happens.
    var restArea: CGRect { area(isRaised: false) }

    func update() {
        let isRaised = dock.pointer != nil || dock.dragged != nil || !dock.starting.isEmpty
        let frame = area(isRaised: isRaised)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if dock.isShown != isShown || (!panel.isVisible && !edgePanel.isVisible) {
            isShown = dock.isShown
            isShown ? show() : hide()
        }
        if !isShown {
            edgePanel.setFrame(
                CGRect(x: frame.minX, y: floor, width: frame.width, height: Self.edge), display: true)
        }
        updateLabel()
        follow()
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
        guard isShown, let index = dock.hovered, dock.tiles.indices.contains(index) else {
            labelled = nil
            return label.orderOut(nil)
        }
        let tile = dock.tiles[index]
        let name = DockPictures.name(of: tile)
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
        let slot = dock.layout.slots[index]
        let isWidget = if case .widget = tile.kind { true } else { false }
        let lift =
            isWidget
            ? 0
            : dock.options.hover == .rise
                ? DockView.rise
                : dock.options.hover == .grow ? slot.width - dock.layout.icon : 0
        label.setFrameOrigin(
            NSPoint(
                x: panel.frame.midX + slot.middle - label.frame.width / 2,
                y: floor + DockView.below + DockView.barHeight(dock.layout.icon) + max(lift, 0)))
        label.orderFrontRegardless()
    }

    // MARK: Pointer

    /// macOS doesn't always say that the pointer left, for example when a window jumps in between.
    private func follow() {
        guard dock.isWanted != (following != nil) else { return }
        following?.invalidate()
        following = nil
        guard dock.isWanted else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPointer() }
        }
        RunLoop.main.add(timer, forMode: .common)
        following = timer
    }

    func checkPointer() { if !panel.frame.contains(NSEvent.mouseLocation) { dock.point(at: nil) } }

    func pointerMoved() {
        let pointer = NSEvent.mouseLocation
        guard panel.frame.contains(pointer) else { return dock.point(at: nil) }
        dock.point(at: pointer.x - panel.frame.midX)
    }

    // MARK: Menus

    private func show(_ menu: NSMenu, over tile: DockTile) {
        guard let view = panel.contentView, let index = dock.tiles.firstIndex(where: { $0.id == tile.id })
        else {
            return
        }
        let slot = dock.layout.slots[index]
        menu.popUp(
            positioning: nil,
            at: NSPoint(
                x: view.bounds.midX + slot.start,
                y: DockView.below + DockView.barHeight(dock.layout.icon) + menu.size.height), in: view)
    }

    func showMenu(_ tile: DockTile) {
        let menu = NSMenu()
        let programs =
            tile.kind == .app
            ? NSWorkspace.shared.runningApplications.filter {
                $0.bundleURL.map(Files.plain) == tile.path
                    || ($0.bundleIdentifier != nil && $0.bundleIdentifier == tile.bundleID)
            } : []
        if tile.kind == .app || tile.kind == .folder || tile.kind == .trash {
            menu.add(Strings.dockOpen) { [dock] in
                if tile.kind == .folder {
                    NSWorkspace.shared.open(URL(filePath: tile.path))
                } else {
                    dock.click(tile)
                }
            }
        }
        if tile.kind == .app || tile.kind == .folder {
            menu.add(Strings.dockShow) {
                NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: tile.path)])
            }
        }
        if let place = tile.place {
            menu.add(Strings.dockTakeOut) { [dock] in dock.remove(at: place) }
        } else if tile.kind == .app, tile.id != DockTile.finder {
            menu.add(Strings.dockKeep) { [dock] in
                dock.keep(DockItem(.app, path: tile.path, bundleID: tile.bundleID))
            }
        }
        if !programs.isEmpty {
            menu.addItem(.separator())
            menu.add(Strings.dockHideApp) { for program in programs { program.hide() } }
            if tile.id != DockTile.finder {
                menu.add(Strings.dockQuitApp) { for program in programs { program.terminate() } }
            }
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        menu.add(Strings.dockSettings) { [dock] in dock.openSettings() }
        show(menu, over: tile)
    }

    func showLengths() {
        guard let tile = dock.tiles.first(where: { $0.kind == .widget(.timer) }) else { return }
        let menu = NSMenu()
        if dock.countdown.isRunning || dock.countdown.isPaused {
            menu.add(dock.countdown.isPaused ? Strings.timerResume : Strings.timerPause) { [dock] in
                dock.toggleCountdown()
            }
            menu.add(Strings.stop) { [dock] in dock.cancelCountdown() }
        } else {
            for minutes in Countdown.lengths {
                menu.add(Strings.minutes(minutes)) { [dock] in dock.startCountdown(minutes: minutes) }
            }
        }
        show(menu, over: tile)
    }

    /// The newest files of a folder. Read only now, because macOS may ask the user first.
    func showFolder(_ tile: DockTile) {
        Task { [weak self] in
            let files = await Task.detached { Self.newest(in: tile.path) }.value
            guard let self else { return }
            let menu = NSMenu()
            for file in files ?? [] {
                let item = menu.add(FileManager.default.displayName(atPath: file.path(percentEncoded: false)))
                {
                    NSWorkspace.shared.open(file)
                }
                let picture = NSWorkspace.shared.icon(forFile: file.path(percentEncoded: false))
                picture.size = NSSize(width: 18, height: 18)
                item.image = picture
            }
            if menu.items.isEmpty {
                menu.addItem(
                    withTitle: files == nil ? Strings.dockNoFolder : Strings.dockEmptyFolder, action: nil,
                    keyEquivalent: "")
            }
            menu.addItem(.separator())
            menu.add(Strings.dockShow) { NSWorkspace.shared.open(URL(filePath: tile.path)) }
            self.show(menu, over: tile)
        }
    }

    nonisolated static func newest(in folder: String) -> [URL]? {
        let key = URLResourceKey.addedToDirectoryDateKey
        guard
            let files = try? FileManager.default.contentsOfDirectory(
                at: URL(filePath: folder), includingPropertiesForKeys: [key], options: .skipsHiddenFiles)
        else { return nil }
        return
            files
            .map { ($0, (try? $0.resourceValues(forKeys: [key]).addedToDirectoryDate) ?? .distantPast) }
            .sorted { $0.1 > $1.1 }.prefix(mostFiles).map(\.0)
    }
}

final class DockPanel: NSPanel {
    init() {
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
        // Not over apps in full screen.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
    }

    override var canBecomeKey: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Waits at the edge of the screen.
private final class DockEdge: NSView {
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
    private weak var owner: DockWindow?
    private var pressed: (tile: DockTile, at: NSPoint)?

    init(dock: Dock, window: DockWindow) {
        self.dock = dock
        owner = window
        super.init(frame: .zero)
        let host = NSHostingView(rootView: DockView(dock: dock))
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

    private func tile(at point: NSPoint) -> DockTile? {
        let index = dock.layout.index(at: point.x - bounds.midX)
        return index.flatMap { dock.tiles.indices.contains($0) ? dock.tiles[$0] : nil }
    }

    override func mouseDown(with event: NSEvent) {
        guard !event.modifierFlags.contains(.control) else { return rightMouseDown(with: event) }
        let point = convert(event.locationInWindow, from: nil)
        pressed = tile(at: point).map { ($0, NSEvent.mouseLocation) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressed, pressed.tile.place != nil else { return }
        let now = NSEvent.mouseLocation
        guard dock.dragged != nil || hypot(now.x - pressed.at.x, now.y - pressed.at.y) > 6 else { return }
        dock.drag(pressed.tile.id, by: now.x - pressed.at.x)
        owner?.update()
    }

    override func mouseUp(with event: NSEvent) {
        guard let pressed else { return }
        self.pressed = nil
        if dock.dragged != nil {
            dock.drop(isFar: NSEvent.mouseLocation.y - pressed.at.y > DockWindow.far)
            owner?.pointerMoved()
        } else if tile(at: convert(event.locationInWindow, from: nil))?.id == pressed.tile.id {
            dock.click(pressed.tile, reveals: event.modifierFlags.contains(.command))
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if let tile = tile(at: convert(event.locationInWindow, from: nil)) { owner?.showMenu(tile) }
    }

    // MARK: Files

    private func files(_ info: any NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        owner?.pointerMoved()
        guard let tile = tile(at: convert(sender.draggingLocation, from: nil)) else { return [] }
        return dock.takes(files(sender), on: tile) == nil ? [] : .generic
    }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { owner?.checkPointer() }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let tile = tile(at: convert(sender.draggingLocation, from: nil)),
            let use = dock.takes(files(sender), on: tile)
        else { return false }
        use()
        return true
    }
}

extension Dock {
    func openSettings() { tools?.openPage?(.dock) }

    /// What dropping these files on a tile would do. Nil when nothing.
    func takes(_ files: [URL], on tile: DockTile) -> (() -> Void)? {
        guard !files.isEmpty else { return nil }
        let kept = files.compactMap { url -> DockItem? in
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else {
                return nil
            }
            let path = Files.plain(url)
            return url.pathExtension == "app"
                ? DockItem(.app, path: path, bundleID: Bundle(url: url)?.bundleIdentifier)
                : DockItem(.folder, path: path)
        }
        // Apps, and folders between the folders, are to be kept. Everything else is opened with the app below it.
        let isForDock =
            kept.count == files.count && (kept.allSatisfy { $0.kind == .app } || tile.kind != .app)
        if isForDock { return { for item in kept { self.keep(item) } } }
        if tile.kind == .app, tile.id != DockTile.finder { return { self.open(files, with: tile) } }
        return nil
    }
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

extension NSMenu {
    @discardableResult
    fileprivate func add(_ title: String, _ act: @escaping () -> Void) -> NSMenuItem {
        let item = ActionMenuItem(title, act)
        addItem(item)
        return item
    }
}
