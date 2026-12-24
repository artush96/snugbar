import SwiftUI

struct MenuView: View {
    let model: PadModel
    let setEnabled: @MainActor (Bool) -> Void
    let allowAccess: () -> Void
    let retry: () -> Void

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
            PadView(layout: model.layout, highlighted: nil, style: .preview)
                .frame(height: Theme.Size.menuPad)
                .opacity(model.isEnabled ? 1 : 0.4)
            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Text(Strings.quit)
                    .font(Theme.Typeface.label)
                    .frame(maxWidth: .infinity, minHeight: Theme.Size.hitTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(Theme.Space.large)
        .frame(width: Theme.Size.menuWidth)
        .foregroundStyle(Theme.Palette.onPad)
        .background(Theme.Palette.pad)
    }

    private var status: String {
        guard model.isEnabled else { return Strings.paused }
        return model.problem.map(Strings.problem) ?? Strings.ready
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

struct FilledButton: View {
    enum Kind {
        case accent, primary, plain

        var fill: Color {
            switch self {
            case .accent: Theme.Palette.accent
            case .primary: Theme.Palette.ink
            case .plain: Theme.Palette.quiet
            }
        }

        var text: Color { self == .primary ? Theme.Palette.onPad : Theme.Palette.ink }
    }

    let title: String
    let kind: Kind
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.Typeface.label)
                .padding(.horizontal, Theme.Space.large)
                .frame(minHeight: Theme.Size.hitTarget)
                .foregroundStyle(kind.text)
                .background(
                    kind.fill,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.control)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
