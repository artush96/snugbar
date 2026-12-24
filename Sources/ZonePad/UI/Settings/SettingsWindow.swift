import AppKit
import SwiftUI

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let model: PadModel
    private let setSuspended: @MainActor (Bool) -> Void
    private var window: NSWindow?

    init(model: PadModel, setSuspended: @escaping @MainActor (Bool) -> Void) {
        self.model = model
        self.setSuspended = setSuspended
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        setSuspended(false)
        window = nil
    }

    private func makeWindow() -> NSWindow {
        let view = SettingsView(store: model.store, startLayout: model.layout.id, setSuspended: setSuspended)
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = Strings.appName
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.appearance = NSAppearance(named: .aqua)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(Theme.Size.settingsWindow)
        window.contentMinSize = Theme.Size.settingsMinimum
        window.center()
        return window
    }
}
