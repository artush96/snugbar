import SnugbarCore
import SwiftUI

/// A page of ordinary settings, in the grouped style of System Settings.
struct SettingsForm<Content: View>: View {
    let pane: SettingsPane
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(pane: pane)
                .padding(.horizontal, Theme.Space.large)
                .padding(.top, Theme.Space.large)
            Form { content }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
        }
        .frame(maxWidth: Theme.Size.formWidth)
        .frame(maxWidth: .infinity)
    }
}

/// A title, and a note under it when there is one.
struct SettingLabel: View {
    let title: String
    var note: String?

    var body: some View {
        // Two texts side by side: a form shows the second one small, below the first.
        Text(title)
        if let note { Text(note).foregroundStyle(Theme.Palette.onWindowMuted) }
    }
}

struct SettingSwitch: View {
    let title: String
    var note: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) { SettingLabel(title: title, note: note) }.tint(Theme.Palette.switchOn)
    }
}

/// One of a few values: side by side when they are short, otherwise in a menu.
struct SettingChoice<Value: Hashable, Item: View>: View {
    let title: String
    var note: String?
    let values: [Value]
    var isMenu = false
    @Binding var selection: Value
    @ViewBuilder let item: (Value) -> Item

    var body: some View {
        if isMenu {
            Picker(selection: $selection) {
                ForEach(values, id: \.self) { item($0).tag($0) }
            } label: {
                SettingLabel(title: title, note: note)
            }
            .pickerStyle(.menu)
        } else {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let note {
                        Text(note).font(.subheadline).foregroundStyle(Theme.Palette.onWindowMuted)
                    }
                }
                Spacer(minLength: Theme.Space.medium)
                Segments(title: title, values: values, selection: $selection, item: item).fixedSize()
            }
        }
    }
}

/// A few short values side by side, with a raised capsule on the chosen one.
struct Segments<Value: Hashable, Item: View>: View {
    let title: String
    let values: [Value]
    @Binding var selection: Value
    @ViewBuilder let item: (Value) -> Item
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(values, id: \.self) { value in
                let isOn = value == selection
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { selection = value }
                } label: {
                    item(value)
                        .font(isOn ? Theme.Typeface.rowChosen : Theme.Typeface.row)
                        .foregroundStyle(isOn ? Theme.Palette.onSegment : Theme.Palette.onWindow)
                        .lineLimit(1)
                        .padding(.horizontal, Theme.Space.medium)
                        .frame(maxWidth: .infinity, minHeight: Theme.Size.segment)
                        .background {
                            if isOn {
                                Capsule().fill(Theme.Palette.segment)
                                    .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "chosen", in: space)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Theme.Palette.control, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

extension ConfigStore {
    func binding<Value>(_ path: WritableKeyPath<AppSettings, Value> & Sendable) -> Binding<Value>
    where Value: Sendable {
        Binding(
            get: { self.settings[keyPath: path] },
            set: { value in self.edit { $0.settings[keyPath: path] = value } })
    }
}
