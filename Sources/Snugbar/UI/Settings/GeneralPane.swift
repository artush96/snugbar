import SnugbarCore
import SwiftUI

/// Snugbar itself: starting, its icon, its permission and its version.
struct GeneralPane: View {
    let store: ConfigStore
    let versions: NewVersions
    let allowAccess: @MainActor () -> Void
    @State private var login = LoginItem.state
    @State private var loginFailed = false
    @State private var isAllowed = Permission.isGranted
    @State private var updateFailure: UpdateFailure?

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
                SettingSwitch(
                    title: Strings.updateLook, note: Strings.updateLookNote,
                    isOn: store.binding(\.looksForUpdates))
                LabeledContent {
                    if versions.found != nil {
                        Button(Strings.updateDownload, action: versions.openPage)
                    } else {
                        Button(Strings.updateCheck) { Task { await versions.check() } }
                            .disabled(versions.state == .asking)
                    }
                } label: {
                    SettingLabel(title: Strings.updateNew, note: Strings.text(of: versions))
                }
                LabeledContent {
                    Button(Strings.updateChoose, action: chooseUpdate)
                } label: {
                    SettingLabel(title: Strings.updateTitle, note: Strings.updateRowNote)
                }
                if let updateFailure { Notice(text: Strings.text(of: updateFailure)) }
            }
        }
        .onAppear(perform: refresh)
        // The user may come back from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in refresh()
        }
    }

    /// The new version does the rest itself, as when it is opened in Finder.
    private func chooseUpdate() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL.downloadsDirectory
        panel.prompt = Strings.update
        guard panel.runModal() == .OK, let file = panel.url else { return }
        updateFailure = nil
        let update = AppUpdate(new: file, old: Bundle.main.bundleURL)
        Task {
            let failure = await Task.detached { () -> UpdateFailure? in
                do throws(UpdateFailure) { try update.check() } catch { return error }
                return nil
            }.value
            guard failure == nil else {
                updateFailure = failure
                return
            }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.arguments = [UpdateRun.agreed]
            configuration.createsNewApplicationInstance = true
            if (try? await NSWorkspace.shared.openApplication(at: file, configuration: configuration)) == nil
            {
                updateFailure = .didNotStart
            }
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
    static var name: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Snugbar"
    }

    static func version(of app: URL) -> String {
        let info = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))
        return info?["CFBundleShortVersionString"] as? String ?? "–"
    }
    /// When this copy was made.
    static var built: Date? {
        let program = Bundle.main.executableURL
        return try? program?.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }
}
