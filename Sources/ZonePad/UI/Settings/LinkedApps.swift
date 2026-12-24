import SwiftUI
import ZonePadCore

/// The apps that open this layout by themselves.
struct LinkedApps: View {
    let store: ConfigStore
    let layout: PadLayout
    @State private var isChoosing = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            HStack {
                Text(Strings.autoTitle).font(Theme.Typeface.heading)
                Spacer()
                FilledButton(title: Strings.addApp, kind: .plain) { isChoosing = true }
                    .disabled(!canAdd)
                    .opacity(canAdd ? 1 : 0.4)
            }
            if !layout.apps.isEmpty {
                AppChips(apps: layout.apps) { app in store.edit { $0.unlink(app.bundleID) } }
            }
            Text(layout.apps.isEmpty ? Strings.autoEmpty : Strings.autoNote)
                .font(Theme.Typeface.note)
                .foregroundStyle(Theme.Palette.onWindowMuted)
            if store.configuration.layouts.count > 1 {
                Text(Strings.autoOneLayout)
                    .font(Theme.Typeface.note)
                    .foregroundStyle(Theme.Palette.onWindowMuted)
            }
        }
        .sheet(isPresented: $isChoosing) {
            AppPicker { app in
                let id = layout.id
                store.edit { $0.link(LinkedApp(bundleID: app.bundleID, name: app.name), to: id) }
            }
        }
    }

    private var canAdd: Bool { layout.apps.count < Configuration.maxAppsPerLayout }
}

/// Chosen apps, each with a button to remove it.
struct AppChips: View {
    let apps: [LinkedApp]
    let remove: (LinkedApp) -> Void

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: Theme.Size.appChip), spacing: Theme.Space.small)],
            alignment: .leading, spacing: Theme.Space.small
        ) {
            ForEach(apps) { chip($0) }
        }
    }

    private func chip(_ app: LinkedApp) -> some View {
        HStack(spacing: Theme.Space.small) {
            AppIcon(bundleID: app.bundleID, size: Theme.Size.rowIcon)
            Text(app.name).font(Theme.Typeface.body).lineLimit(1)
            Spacer(minLength: 0)
            Button {
                remove(app)
            } label: {
                Image(systemName: "xmark")
                    .font(Theme.Typeface.note)
                    .frame(width: Theme.Size.hitTarget, height: Theme.Size.hitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Strings.removeApp(app.name))
            .help(Strings.removeApp(app.name))
        }
        .padding(.leading, Theme.Space.small)
        .background(Theme.Palette.quiet, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
    }
}

/// An app's icon, or a plain symbol when the app is no longer installed.
struct AppIcon: View {
    let bundleID: String
    let size: CGFloat

    var body: some View {
        Group {
            if let icon = AppIcons.icon(bundleID: bundleID) {
                Image(nsImage: icon).resizable()
            } else {
                Image(systemName: "app.dashed").resizable().scaledToFit()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
