import SwiftUI
import UniformTypeIdentifiers

struct AppPicker: View {
    @State var catalog = AppCatalog()
    let choose: (InstalledApp) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        let found = AppCatalog.filter(catalog.apps, by: search)
        VStack(spacing: Theme.Space.medium) {
            TextBox(title: Strings.searchApps, prompt: Strings.searchApps, text: $search)
            Group {
                if catalog.isLoading, catalog.apps.isEmpty {
                    ProgressView(Strings.loadingApps)
                } else if found.isEmpty {
                    Text(Strings.noApps)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(found) { app in
                                OptionRow(title: app.name, isOn: false) {
                                    pick(app)
                                } icon: {
                                    if let icon = AppIcons.icon(bundleID: app.bundleID) {
                                        Image(nsImage: icon).resizable()
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                FilledButton(title: Strings.otherApp, kind: .plain, action: browse)
                Spacer()
                FilledButton(title: Strings.cancel, kind: .plain) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .font(Theme.Typeface.body)
        .foregroundStyle(Theme.Palette.onWindow)
        .padding(Theme.Space.large)
        .frame(width: Theme.Size.picker.width, height: Theme.Size.picker.height)
        .background(Theme.Palette.window)
        .task { await catalog.refresh() }
    }

    private func pick(_ app: InstalledApp) {
        choose(app)
        dismiss()
    }

    private func browse() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        guard panel.runModal() == .OK, let app = panel.url.flatMap(InstalledApp.init) else { return }
        pick(app)
    }
}
