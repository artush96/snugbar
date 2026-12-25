import AppKit
import SwiftUI

extension NSWindow {
    /// To the top, also when another app is in front. The plain `activate()` is refused to an app without a Dock icon, and
    /// then the window stays below.
    func bringUp() {
        StagePresence.shared.opened(self)
        collectionBehavior.insert(.moveToActiveSpace)
        NSApplication.shared.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }
}

/// A small window for using one tool, apart from the settings.
@MainActor
final class ToolWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var onClose: (() -> Void)?

    var isOpen: Bool { window != nil }

    /// - Parameter onClose: also called when `close` is used.
    func show(_ title: String, size: CGSize, content: some View, onClose: @escaping () -> Void = {}) {
        close()
        let host = NSHostingController(
            rootView: content.foregroundStyle(Theme.Palette.onWindow)
                .frame(width: size.width, height: size.height)
                .background(Theme.Palette.windowTint)
                .background(WindowBlur())
                .ignoresSafeArea())
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.title = title
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        for button in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(size)
        window.center()
        self.window = window
        self.onClose = onClose
        window.bringUp()
        window.makeFirstResponder(nil)
    }

    func bringUp() { window?.bringUp() }

    func close() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        if let window { StagePresence.shared.closed(window) }
        window = nil
        let onClose = onClose
        self.onClose = nil
        onClose?()
    }
}
