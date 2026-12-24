import SwiftUI

struct MenuView: View {
    let model: PadModel
    let setEnabled: @MainActor (Bool) -> Void
    let allowAccess: () -> Void
    let retry: () -> Void
    let openHistory: () -> Void
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.large) {
            HStack {
                VStack(alignment: .leading, spacing: Theme.Space.small / 2) {
                    Text(Strings.appName).font(Theme.Typeface.heading)
                    Text(status)
                        .font(Theme.Typeface.note)
                        .foregroundStyle(Theme.Palette.onPadMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Theme.Space.medium)
                Toggle(Strings.appName, isOn: Binding(get: { model.isEnabled }, set: { setEnabled($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(Theme.Palette.accent)
                    .frame(minWidth: Theme.Size.hitTarget, minHeight: Theme.Size.hitTarget)
            }
            fixButton
            VStack(spacing: Theme.Space.small) {
                if model.layouts.count > 1 { LayoutHeader(layouts: model.layouts, index: model.layoutIndex) }
                PadView(layout: model.layout, layouts: model.layouts, highlighted: nil, style: .preview)
                    .frame(height: Theme.Size.menuPad)
            }
            .padding(Theme.Space.small)
            .background(Theme.Palette.zone, in: RoundedRectangle(cornerRadius: Theme.Radius.zone))
            .opacity(model.isEnabled ? 1 : 0.4)
            VStack(spacing: 0) {
                MenuRow(title: Strings.historyTitle, action: openHistory)
                MenuRow(title: Strings.settings, action: openSettings)
                MenuRow(title: Strings.quit) { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(Theme.Space.large)
        .frame(width: Theme.Size.menuWidth)
        .foregroundStyle(Theme.Palette.onPad)
        .background(Theme.Palette.pad)
    }

    private var status: String {
        guard model.isEnabled else { return Strings.paused }
        return model.problem.map(Strings.problem)
            ?? (model.isAlwaysOn ? Strings.alwaysOnNow(model.layout.name) + " " : "")
            + Strings.ready(model.store.settings.holdKey.title.lowercased())
    }

    @ViewBuilder private var fixButton: some View {
        if model.isEnabled {
            switch model.problem {
            case .needsPermission:
                FilledButton(title: Strings.allowAccess, kind: .accent, action: allowAccess)
            case .pointerGuardUnavailable, .trackpadUnavailable:
                FilledButton(title: Strings.tryAgain, kind: .accent, action: retry)
            case .action, nil: EmptyView()
            }
        }
    }
}

private struct MenuRow: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.Typeface.label)
                .frame(maxWidth: .infinity, minHeight: Theme.Size.hitTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
