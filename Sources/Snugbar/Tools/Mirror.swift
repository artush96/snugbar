import AppKit
import Observation
import SnugbarCore
import SwiftUI

/// A quick look at yourself. The camera is on only while the window is open.
@MainActor
@Observable
final class Mirror: Tool {
    enum State: Equatable { case starting, running, refused, noCamera }

    private(set) var isOpen = false
    private(set) var state = State.starting
    private(set) var isShortcutTaken = false
    /// Stays until the user closes it.
    var isPinned = false {
        didSet { if isPinned != oldValue { closeLater() } }
    }

    @ObservationIgnored let settings: ConfigStore
    @ObservationIgnored let camera: any MirrorCamera
    @ObservationIgnored private let showsWindow: Bool
    @ObservationIgnored private let hotKey = HotKey()
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var clicks: Any?
    @ObservationIgnored private var closing: Timer?
    @ObservationIgnored private var isAsking = false
    @ObservationIgnored private var shown: MirrorSettings?
    /// Tells an answer of the camera for an earlier opening apart.
    @ObservationIgnored private var turn = 0

    @ObservationIgnored var isSuspended = false {
        didSet { if isSuspended != oldValue { followShortcut() } }
    }

    init(settings: ConfigStore, camera: any MirrorCamera = LiveCamera(), showsWindow: Bool = true) {
        self.settings = settings
        self.camera = camera
        self.showsWindow = showsWindow
        hotKey.onPress = { [weak self] in self?.toggle() }
    }

    private var options: MirrorSettings { settings.settings.mirror }

    func run(_ action: ToolAction) throws(ActionFailure) { toggle() }

    func toggle() { isOpen ? close() : open() }

    func open() {
        guard !isOpen, !isAsking else { return }
        guard camera.access != .notAsked else {
            // First the question of macOS, then the window: a click on that question would close it.
            isAsking = true
            Task { [weak self, camera] in
                await camera.ask()
                guard let self, self.isAsking else { return }
                self.isAsking = false
                if camera.access != .notAsked { self.open() }
            }
            return
        }
        isOpen = true
        camera.onChange = { [weak self] in self?.startCamera() }
        startCamera()
        if showsWindow { showPanel() }
        closeLater()
    }

    func close() {
        guard isOpen else { return }
        turn += 1
        isOpen = false
        isPinned = false
        camera.onChange = nil
        camera.stop()
        closing?.invalidate()
        closing = nil
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        panel?.close()
        panel = nil
    }

    func stop() {
        isAsking = false
        close()
        hotKey.stop()
    }

    func settingsChanged() {
        followShortcut()
        guard isOpen, shown != options else { return }
        let needsCamera = shown?.camera != options.camera || shown?.isMirrored != options.isMirrored
        shown = options
        if needsCamera { startCamera() }
        place()
        closeLater()
    }

    private func startCamera() {
        shown = options
        guard camera.access == .allowed else {
            state = .refused
            return
        }
        if state != .running { state = .starting }
        turn += 1
        let current = turn
        Task { [weak self, camera, options] in
            let isRunning = await camera.start(options.camera, isMirrored: options.isMirrored)
            guard let self, self.turn == current else { return }
            self.state = isRunning ? .running : .noCamera
        }
    }

    private func closeLater() {
        closing?.invalidate()
        closing = nil
        guard isOpen, !isPinned, options.closesAfter != MirrorSettings.never else { return }
        let timer = Timer(timeInterval: Double(options.closesAfter), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        RunLoop.main.add(timer, forMode: .common)
        closing = timer
    }

    private func showPanel() {
        let panel = MirrorPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false)
        panel.contentView = NSHostingView(rootView: MirrorView(mirror: self))
        panel.title = Strings.mirror
        panel.onCancel = { [weak self] in self?.close() }
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        self.panel = panel
        place()
        panel.makeKeyAndOrderFront(nil)
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in
            guard let self, !self.isPinned else { return }
            self.close()
        }
    }

    /// At the top in the middle, where the camera of most Macs is. A window the user moved keeps its middle.
    private func place() {
        guard let panel else { return }
        let size = Theme.Size.mirror(options.size, options.shape)
        let pointer = NSEvent.mouseLocation
        var centre = panel.frame.midX
        var top = panel.frame.maxY
        if !panel.isVisible,
            let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? .main
        {
            centre = screen.visibleFrame.midX
            top = screen.visibleFrame.maxY - Theme.Space.small
        }
        panel.setFrame(
            NSRect(x: centre - size.width / 2, y: top - size.height, width: size.width, height: size.height),
            display: true)
        panel.invalidateShadow()
    }

    private func followShortcut() {
        isShortcutTaken = !hotKey.set(isSuspended ? nil : options.shortcut)
    }
}

/// Closes with Esc, without making Snugbar the active app.
private final class MirrorPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}
