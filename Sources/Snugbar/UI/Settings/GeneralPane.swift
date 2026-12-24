import SnugbarCore
import SwiftUI

/// Snugbar itself: starting, its icon, its permission and its version.
struct GeneralPane: View {
    let store: ConfigStore
    let allowAccess: @MainActor () -> Void
    @State private var login = LoginItem.state
    @State private var loginFailed = false
    @State private var isAllowed = Permission.isGranted

    var body: some View {
        SettingsForm(pane: .general) {
            Section {
                loginRow
                SettingChoice(
                    title: Strings.menuIconTitle, values: MenuIcon.allCases,
                    selection: store.binding(\.menuIcon)
                ) {
                    Image(systemName: $0.symbol).accessibilityLabel(Strings.title(of: $0))
                }
            }
            Section(Strings.permission) {
                LabeledContent {
                    if isAllowed {
                        Label(Strings.allowed, systemImage: "checkmark")
                            .foregroundStyle(Theme.Palette.granted)
                    } else {
                        Button(Strings.allowAccess + "…", action: allowAccess)
                    }
                } label: {
                    SettingLabel(title: Strings.permissionRow, note: Strings.permissionRowNote)
                }
            }
            Section(Strings.about) {
                LabeledContent {
                    Text(AppVersion.current)
                } label: {
                    SettingLabel(title: Strings.version, note: Strings.licenseNote)
                }
            }
        }
        .onAppear(perform: refresh)
        // The user may come back from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in refresh()
        }
    }

    private func refresh() {
        login = LoginItem.state
        isAllowed = Permission.isGranted
    }

    @ViewBuilder private var loginRow: some View {
        SettingSwitch(
            title: Strings.openAtLogin, note: Strings.openAtLoginNote,
            isOn: Binding(
                get: { login != .off },
                set: { isOn in
                    do {
                        try LoginItem.set(isOn)
                        loginFailed = false
                    } catch {
                        Log.config.error("Login item: \(error.localizedDescription, privacy: .public)")
                        loginFailed = true
                    }
                    login = LoginItem.state
                }))
        if login == .needsApproval {
            LabeledContent {
                Button(Strings.openLoginItems, action: LoginItem.openSystemSettings)
            } label: {
                Text(Strings.loginApproval)
            }
        } else if loginFailed {
            Notice(text: Strings.loginFailed)
        }
    }
}

enum AppVersion {
    static var current: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    }
}
