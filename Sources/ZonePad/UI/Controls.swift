import SwiftUI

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
    var fillsWidth = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.Typeface.label)
                .padding(.horizontal, Theme.Space.large)
                .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: Theme.Size.hitTarget)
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

/// One choice out of several, shown side by side.
struct ChoiceButton<Content: View>: View {
    let isOn: Bool
    var fill = Theme.Palette.accent
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        Button(action: action) {
            content
                .font(Theme.Typeface.label)
                .frame(maxWidth: .infinity, minHeight: Theme.Size.hitTarget)
                .foregroundStyle(isOn && fill == Theme.Palette.ink ? Theme.Palette.onPad : Theme.Palette.ink)
                .background(
                    isOn ? fill : Theme.Palette.quiet,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.control)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A row in a list of options.
struct OptionRow<Icon: View>: View {
    let title: String
    var detail = ""
    let isOn: Bool
    let action: () -> Void
    @ViewBuilder let icon: Icon

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.medium) {
                icon.frame(width: Theme.Size.rowIcon, height: Theme.Size.rowIcon)
                Text(title).lineLimit(2)
                Spacer(minLength: Theme.Space.small)
                Text(detail).foregroundStyle(isOn ? Theme.Palette.ink : Theme.Palette.onWindowMuted)
            }
            .font(Theme.Typeface.body)
            .padding(.horizontal, Theme.Space.medium)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.hitTarget, alignment: .leading)
            .background(isOn ? Theme.Palette.accent : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct TextBox: View {
    let title: String
    let prompt: String
    @Binding var text: String

    var body: some View {
        TextField(title, text: $text, prompt: Text(prompt).foregroundStyle(Theme.Palette.onWindowMuted))
            .textFieldStyle(.plain)
            .font(Theme.Typeface.body)
            .padding(.horizontal, Theme.Space.medium)
            .frame(minHeight: Theme.Size.hitTarget)
            .background(Theme.Palette.field, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.Palette.fieldEdge))
    }
}

struct Notice: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.Typeface.note)
            .padding(Theme.Space.medium)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Palette.warning, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
    }
}
