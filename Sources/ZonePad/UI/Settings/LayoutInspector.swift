import SwiftUI
import ZonePadCore

/// What belongs to a whole layout: its name, style, size and apps.
struct LayoutInspector: View {
    let store: ConfigStore
    let layout: PadLayout
    let duplicate: () -> Void
    let export: () -> Void
    let showAlwaysOn: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.large) {
                InspectorSection(title: Strings.name) {
                    TextBox(title: Strings.layoutName, prompt: Strings.layoutName, text: name)
                }
                InspectorSection(title: Strings.layoutStyle) {
                    picker(Strings.layoutStyle, PadLayout.Style.allCases, \.style) {
                        $0 == .grid ? Strings.styleGrid : Strings.styleControls
                    }
                }
                if layout.style == .grid {
                    InspectorSection(title: Strings.gridSize) {
                        picker(Strings.gridSize, PadGrid.choices, \.grid) { "\($0.columns) × \($0.rows)" }
                    }
                } else {
                    alwaysOn
                }
                LinkedApps(store: store, layout: layout)
                HStack(spacing: Theme.Space.small) {
                    Button(Strings.duplicate, action: duplicate)
                        .disabled(!store.configuration.canAddLayout)
                    Button(Strings.exportThis, action: export)
                    Button(Strings.delete) {
                        let id = layout.id
                        store.edit { $0.delete(id) }
                    }
                    .disabled(!store.configuration.canDeleteLayout)
                }
            }
            .padding(Theme.Space.large)
        }
    }

    private var alwaysOn: some View {
        let isOn = store.configuration.alwaysOnLayout?.id == layout.id
        return InspectorSection(title: Strings.alwaysOn) {
            HStack {
                Text(isOn ? Strings.on : Strings.off).font(Theme.Typeface.row)
                Spacer()
                Button(Strings.changeInPad, action: showAlwaysOn)
            }
        }
    }

    private func picker<Value: Hashable>(
        _ title: String, _ values: [Value], _ path: WritableKeyPath<PadLayout, Value> & Sendable,
        label: @escaping (Value) -> String
    ) -> some View {
        let id = layout.id
        return Segments(
            title: title, values: values,
            selection: Binding(
                get: { layout[keyPath: path] },
                set: { value in store.edit { $0.update(id) { $0[keyPath: path] = value } } })
        ) {
            Text(label($0))
        }
    }

    private var name: Binding<String> {
        let id = layout.id
        return Binding(
            get: { store.configuration.layouts.first { $0.id == id }?.name ?? "" },
            set: { text in store.edit(group: "layout-\(id)") { $0.update(id) { $0.name = text } } })
    }
}
