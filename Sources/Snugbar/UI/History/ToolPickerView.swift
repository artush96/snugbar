import SnugbarCore
import SwiftUI

struct ToolPickerView: View {
    @Bindable var picker: ToolPicker
    let open: (ToolID) -> Void
    let openAll: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            bar
            let found = picker.found
            if found.isEmpty {
                Text(picker.hasTools ? Strings.historyNothingFound : Strings.noTools)
                    .font(Theme.Typeface.body)
                    .foregroundStyle(Theme.Palette.glassMuted)
                    .multilineTextAlignment(.center)
                    .padding(Theme.Space.extraLarge)
            } else if picker.look == .apps {
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: Theme.Space.small),
                        count: ToolPicker.columns),
                    spacing: Theme.Space.small
                ) {
                    ForEach(found, id: \.self) { tile($0) }
                }
                .padding(Theme.Space.medium)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(found, id: \.self) { row($0) }
                    }
                    .padding(Theme.Space.small)
                }
                .frame(
                    height: min(
                        CGFloat(found.count) * Theme.Size.historyRow + 2 * Theme.Space.small,
                        Theme.Size.historyList))
            }
        }
        .onChange(of: picker.selected) { _, selected in
            // The cursor stays in the search field, so VoiceOver has to be told.
            if let selected { AccessibilityNotification.Announcement(SettingsPane(selected).title).post() }
        }
    }

    private var bar: some View {
        HStack(spacing: 0) {
            ForEach(ToolLook.allCases, id: \.self) { look in
                button(look == .apps ? Strings.asApps : Strings.asList, isOn: look == picker.look) {
                    picker.look = look
                }
                .accessibilityAddTraits(look == picker.look ? .isSelected : [])
            }
            Spacer(minLength: 0)
            button(Strings.toolsOnOff + "…", isOn: false, action: openAll)
        }
        .padding(.horizontal, Theme.Space.medium)
        .padding(.top, Theme.Space.small)
    }

    private func button(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.Typeface.label)
                .padding(.horizontal, Theme.Space.medium)
                .frame(height: Theme.Size.historyFilter)
                .contentShape(Capsule())
        }
        .buttonStyle(HoverButtonStyle(shape: Capsule(), isOn: isOn))
        .frame(height: Theme.Size.hitTarget)
    }

    private func tile(_ id: ToolID) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.preview)
        return Button {
            open(id)
        } label: {
            VStack(spacing: 6) {
                ToolBadge(id: id)
                Text(id == .watch ? Strings.watchShort : SettingsPane(id).title).font(Theme.Typeface.note)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Text(picker.status(of: id))
                    .font(Theme.Typeface.caption)
                    .foregroundStyle(Theme.Palette.glassMuted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .frame(height: Theme.Size.toolTile)
            .contentShape(shape)
        }
        .buttonStyle(HoverButtonStyle(shape: shape, isOn: id == picker.selected))
        .modifier(ToolLabel(id: id, status: picker.status(of: id), isSelected: id == picker.selected))
    }

    private func row(_ id: ToolID) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.historyRow)
        return Button {
            open(id)
        } label: {
            HStack(spacing: Theme.Space.medium) {
                Image(systemName: SettingsPane(id).symbol)
                    .font(Theme.Typeface.smallIcon)
                    .frame(width: Theme.Size.rowIcon)
                Text(SettingsPane(id).title).font(Theme.Typeface.body)
                Spacer(minLength: Theme.Space.medium)
                Text(picker.status(of: id)).font(Theme.Typeface.note).foregroundStyle(
                    Theme.Palette.glassMuted)
            }
            .lineLimit(1)
            .padding(.horizontal, Theme.Space.medium)
            .frame(height: Theme.Size.historyRow)
            .contentShape(shape)
        }
        .buttonStyle(HoverButtonStyle(shape: shape, isOn: id == picker.selected))
        .modifier(ToolLabel(id: id, status: picker.status(of: id), isSelected: id == picker.selected))
    }
}

private struct ToolLabel: ViewModifier {
    let id: ToolID
    let status: String
    let isSelected: Bool

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(SettingsPane(id).title)
            .accessibilityValue(status)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// The picture of a tool, like the icon of an app.
struct ToolBadge: View {
    let id: ToolID

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.zone, style: .continuous)
        Image(systemName: SettingsPane(id).symbol)
            .font(Theme.Typeface.zoneIcon)
            .foregroundStyle(.white)
            .frame(width: Theme.Size.toolBadge, height: Theme.Size.toolBadge)
            .background(Theme.Palette.badge(of: id).gradient, in: shape)
            .overlay(shape.strokeBorder(.white.opacity(0.25)))
            .accessibilityHidden(true)
    }
}
