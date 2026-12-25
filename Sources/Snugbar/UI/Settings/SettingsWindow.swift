import AppKit
import SwiftUI

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let model: PadModel
    private let history: HistoryController
    private let tools: ToolHost
    private let place: SettingsPlace
    private let actions: SettingsView.Actions
    private var window: NSWindow?
    var isOpen: Bool { window?.isVisible == true }

    init(
        model: PadModel, history: HistoryController, tools: ToolHost,
        place: SettingsPlace = SettingsPlace(defaults: .standard),
        actions: SettingsView.Actions
    ) {
        self.place = place
        self.model = model
        self.history = history
        self.tools = tools
        self.actions = actions
    }

    /// - Parameter pane: nil keeps the one used last.
    func show(_ pane: SettingsPane? = nil) {
        if let pane { place.pane = pane }
        let window = window ?? makeWindow()
        self.window = window
        window.bringUp()
        // Otherwise macOS marks the first button it finds, as if the user had chosen it.
        window.makeFirstResponder(nil)
    }

    func windowWillClose(_ notification: Notification) {
        actions.setSuspended(false)
        if let window { StagePresence.shared.closed(window) }
        window = nil
    }

    private func makeWindow() -> NSWindow {
        let host = NSHostingController(
            rootView: SettingsView(
                model: model, history: history, tools: tools, place: place, actions: actions))
        // Without this, scrolling areas reach up behind the title bar and catch clicks meant for the panel's tabs.
        host.safeAreaRegions = []
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .resizable, .fullSizeContentView]
        window.title = Strings.settings
        // The pages reach the top of the window. An empty toolbar gives its three buttons room in the sidebar.
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unified
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(Theme.Size.settingsWindow)
        window.contentMinSize = Theme.Size.settingsMinimum
        window.center()
        return window
    }
}
