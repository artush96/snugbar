import AppKit
import SwiftUI

/// Explains the permission, then waits for it. The system prompt appears only when the button is clicked.
@MainActor
final class PermissionWindow: NSObject, NSWindowDelegate {
    private let onGranted: () -> Void
    private var window: NSWindow?
    private var poll: Timer?

    init(onGranted: @escaping () -> Void) {
        self.onGranted = onGranted
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        window.bringUp()
        guard poll == nil else { return }
        poll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, Permission.isGranted else { return }
                self.window?.close()
                self.onGranted()
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        poll?.invalidate()
        poll = nil
        if let window { StagePresence.shared.closed(window) }
        window = nil
    }

    private func makeWindow() -> NSWindow {
        let view = PermissionView(
            era: .current, openSettings: Permission.request, dismiss: { [weak self] in self?.window?.close() }
        )
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = Strings.appName
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        return window
    }
}
