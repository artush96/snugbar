import AppKit
import SwiftUI

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let model: PadModel
    private let history: HistoryController
    private let place = SettingsPlace()
    private let setSuspended: @MainActor (Bool) -> Void
    private var window: NSWindow?

    init(model: PadModel, history: HistoryController, setSuspended: @escaping @MainActor (Bool) -> Void) {
        self.model = model
        self.history = history
        self.setSuspended = setSuspended
    }

    /// - Parameter tab: nil keeps the one used last.
    func show(_ tab: SettingsPlace.Tab? = nil) {
        if let tab { place.tab = tab }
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
        let view = SettingsView(
            store: model.store, startLayout: model.layout.id, setSuspended: setSuspended, history: history,
            place: place)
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
