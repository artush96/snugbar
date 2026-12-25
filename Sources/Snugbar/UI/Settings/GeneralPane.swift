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
    @State private var isUpdating = false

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
                    Button(Strings.updateChoose, action: chooseUpdate).disabled(isUpdating)
                } label: {
                    SettingLabel(
                        title: Strings.updateTitle,
                        note: isUpdating ? Strings.updateChecking : Strings.updateRowNote)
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
        panel.allowedContentTypes = UpdatePackage.types
        panel.directoryURL = URL.downloadsDirectory
        panel.prompt = Strings.update
        guard panel.runModal() == .OK, let file = panel.url else { return }
        updateFailure = nil
        isUpdating = true
        Task {
            defer { isUpdating = false }
            let package = UpdatePackage()
            do throws(UpdateFailure) {
                let app = try await package.app(from: file, for: Bundle.main.bundleURL)
                guard isWanted(app) else { return await package.clear() }
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.arguments = [UpdateRun.agreed]
                configuration.createsNewApplicationInstance = true
                guard
                    (try? await NSWorkspace.shared.openApplication(at: app, configuration: configuration))
                        != nil
                else {
                    await package.clear()
                    throw .didNotStart
                }
            } catch { updateFailure = error }
        }
    }

    /// In a folder with many downloads it is easy to choose an old one.
    private func isWanted(_ app: URL) -> Bool {
        let version = AppVersion.version(of: app)
        guard let new = ReleaseVersion(version), let old = ReleaseVersion(AppVersion.current), new < old
        else {
            return true
        }
        let alert = NSAlert()
        alert.messageText = Strings.updateOlder(version)
        alert.informativeText = Strings.updateOlderNote(AppVersion.current)
        alert.addButton(withTitle: Strings.cancel)
        alert.addButton(withTitle: Strings.updateOlderUse)
        return alert.runModal() == .alertSecondButtonReturn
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
