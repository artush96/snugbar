import AppKit
import SwiftUI

@main
struct ZonePadApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        // The app lives in the menu bar and opens its own windows. This scene only brings the standard menus,
        // which make shortcuts such as ⌘C and ⌘V work in text fields.
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button(Strings.settingsMenu) { delegate.settingsWindow.show() }.keyboardShortcut(",")
                }
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = PadModel(store: ConfigStore())
    private(set) lazy var controller = PadController(model: model, runner: ActionRunner())
    private(set) lazy var history = HistoryController(settings: model.store, runner: ActionRunner())
    private(set) lazy var permissionWindow = PermissionWindow { [weak self] in self?.start() }
    private(set) lazy var settingsWindow = SettingsWindow(model: model, history: history) { [weak self] in
        self?.controller.isSuspended = $0
        self?.history.isSuspended = $0
    }
    private var overlay: OverlayPanel?
    private var statusItem: StatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.accessory)
        overlay = OverlayPanel(model: model)
        history.openSettings = { [weak self] in self?.settingsWindow.show(.clipboard) }
        history.allowAccess = { [weak self] in self?.permissionWindow.show() }
        statusItem = StatusItem(
            model: model, history: history,
            actions: StatusItem.Actions(
                setPadEnabled: { [weak self] in self?.controller.setEnabled($0) },
                allowAccess: { [weak self] in self?.permissionWindow.show() },
                retry: { [weak self] in self?.start() },
                openSettings: { [weak self] in self?.settingsWindow.show() }))
        start()
        if model.problem == .needsPermission { permissionWindow.show() }
    }

    /// Safe to call again, for example after permission is granted.
    func start() {
        controller.start()
        history.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
        history.stop()
        model.store.flush()
    }
}
