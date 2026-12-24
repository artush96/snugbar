import AppKit
import SwiftUI

@main
struct ZonePadApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuView(
                model: delegate.model,
                setEnabled: delegate.controller.setEnabled,
                allowAccess: delegate.permissionWindow.show,
                retry: delegate.controller.start,
                openSettings: delegate.settingsWindow.show)
        } label: {
            Image(systemName: delegate.model.isPadVisible ? "rectangle.grid.3x2.fill" : "rectangle.grid.3x2")
                .accessibilityLabel(Strings.appName)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = PadModel(store: ConfigStore())
    private(set) lazy var controller = PadController(model: model, runner: ActionRunner())
    private(set) lazy var permissionWindow = PermissionWindow { [weak self] in self?.controller.start() }
    private(set) lazy var settingsWindow = SettingsWindow(model: model) { [weak self] in
        self?.controller.isSuspended = $0
    }
    private var overlay: OverlayPanel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.accessory)
        overlay = OverlayPanel(model: model)
        controller.start()
        if model.problem == .needsPermission { permissionWindow.show() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
        model.store.flush()
    }
}
