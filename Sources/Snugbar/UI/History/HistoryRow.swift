import SwiftUI

/// One copy in the list. A click uses it, and the button at the right opens it in its own app.
struct HistoryRow: View {
    let clip: Clip
    /// 1 for the first row.
    let number: Int
    /// Its place among the rows chosen together.
    let place: Int?
    let isSelected: Bool
    let model: HistoryModel
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: Theme.Space.medium) {
            ClipPicture(clip: clip)
            if !clip.name.isEmpty {
                Text(clip.name).font(Theme.Typeface.label).lineLimit(1).layoutPriority(1)
            }
            Text(clip.title)
                .font(Theme.Typeface.body)
                .foregroundStyle(clip.name.isEmpty ? Color.primary : Theme.Palette.glassMuted)
                .lineLimit(1)
                .truncationMode(.tail)
            if !clip.excerpt.isEmpty {
                Text(clip.excerpt)
                    .font(Theme.Typeface.note)
                    .foregroundStyle(Theme.Palette.glassMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if clip.size > 0 {
                Text(clip.size.formatted(.byteCount(style: .file)))
                    .font(Theme.Typeface.note.monospacedDigit())
                    .foregroundStyle(Theme.Palette.glassMuted)
            }
            if clip.isPinned {
                Image(systemName: "pin.fill")
                    .font(Theme.Typeface.note)
                    .foregroundStyle(Theme.Palette.glassMuted)
            }
            hint
            openButton.frame(width: Theme.Size.historyHint)
        }
        .padding(.horizontal, Theme.Space.medium)
        .frame(height: Theme.Size.historyRow)
        .background(
            isSelected ? Theme.Palette.glassSelection : isHovered ? Theme.Palette.glassHover : .clear,
            in: RoundedRectangle(cornerRadius: Theme.Radius.historyRow)
        )
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active:
                isHovered = true
                model.onPoint?(clip, true)
            case .ended:
                isHovered = false
                model.onPoint?(clip, false)
            }
        }
        .onTapGesture(perform: click)
        .overlay(RowAnchor(clip: clip, model: model))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(clip.name.isEmpty ? clip.title : "\(clip.name), \(clip.title)")
        .accessibilityValue(value)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, click)
        .accessibilityActions {
            if clip.canOpen { Button(Strings.historyOpen) { model.open(clip) } }
        }
    }

    /// What the preview shows to people who use the pointer.
    private var value: String {
        [
            clip.isPinned ? Strings.historyPinned : "", clip.origin.name,
            Strings.previewTime(clip.madeAt, isExact: clip.isTimeExact),
        ].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// The row's key, or its place among the rows chosen together.
    private var hint: some View {
        Group {
            if let place {
                Text((place + 1).formatted())
                    .foregroundStyle(Theme.Palette.ink)
                    .padding(.horizontal, Theme.Space.small)
                    .background(Theme.Palette.accent, in: Capsule())
            } else if number <= 9 {
                Text("⌘\(number)").foregroundStyle(Theme.Palette.glassMuted)
            }
        }
        .font(Theme.Typeface.note.monospacedDigit())
        .frame(width: Theme.Size.historyHint, alignment: .trailing)
    }

    @ViewBuilder private var openButton: some View {
        if clip.canOpen {
            Button {
                model.open(clip)
            } label: {
                Image(systemName: "arrow.up.forward.app")
                    .font(Theme.Typeface.smallIcon)
                    .frame(width: Theme.Size.historyHint, height: Theme.Size.historyRow)
                    .contentShape(Rectangle())
            }
            .buttonStyle(HoverButtonStyle(shape: RoundedRectangle(cornerRadius: Theme.Radius.historyPicture)))
            .help(Strings.historyOpenHelp)
        } else {
            Color.clear
        }
    }

    private func click() {
        let keys = NSEvent.modifierFlags
        if keys.contains(.command) {
            model.toggle(clip)
        } else if keys.contains(.shift) {
            model.extend(to: clip)
        } else {
            model.use(clip)
        }
    }
}

/// A button on glass that answers the pointer.
struct HoverButtonStyle<Outline: Shape>: ButtonStyle {
    let shape: Outline
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        Look(shape: shape, isOn: isOn, configuration: configuration)
    }

    private struct Look: View {
        let shape: Outline
        let isOn: Bool
        let configuration: ButtonStyleConfiguration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .background(
                    isOn || configuration.isPressed
                        ? Theme.Palette.glassSelection : isHovered ? Theme.Palette.glassHover : .clear,
                    in: shape
                )
                .onHover { isHovered = $0 }
        }
    }
}
