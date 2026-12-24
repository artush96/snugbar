import SwiftUI
import ZonePadCore

/// Whether one edge of a control pad is a slider, buttons or normal trackpad.
struct EdgeInspector: View {
    let store: ConfigStore
    let layoutID: UUID
    let edge: PadEdge

    private var part: EdgePart {
        store.configuration.layouts.first { $0.id == layoutID }?.controls[edge] ?? EdgePart(.off)
    }

    var body: some View {
        InspectorSection(title: Strings.placeTitle(edge.title)) {
            Segments(
                title: Strings.placeKind, values: EdgePart.Kind.allCases, selection: binding(\.kind)
            ) {
                Text($0.title)
            }
            if part.kind == .off { note(Strings.offNote) }
        }
        switch part.kind {
        case .off: EmptyView()
        case .slider:
            InspectorSection(title: Strings.slides) {
                Picker(Strings.slides, selection: binding(\.slider)) {
                    ForEach(EdgeSlider.functions, id: \.self) {
                        Label($0.title, systemImage: $0.symbol).tag($0)
                    }
                }
                .labelsHidden()
                if part.slider == .media { note(Strings.mediaNote) }
                note(Strings.cancelNote)
            }
            if part.slider == .media {
                InspectorSection(title: Strings.skipButtons) {
                    Segments(
                        title: Strings.skipButtons, values: EdgePart.skips, selection: binding(\.skip)
                    ) {
                        Text($0 == 0 ? Strings.off : Strings.seconds($0))
                    }
                    if part.skip > 0 { note(Strings.skipNote) }
                }
            }
        case .buttons:
            InspectorSection(title: Strings.buttonCount) {
                Segments(
                    title: Strings.buttonCount, values: Array(1...PadEdge.maxButtons),
                    selection: binding(\.buttons)
                ) {
                    Text("\($0)")
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Theme.Typeface.note)
            .foregroundStyle(Theme.Palette.onWindowMuted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func binding<Value>(_ path: WritableKeyPath<EdgePart, Value> & Sendable) -> Binding<Value> {
        Binding(get: { part[keyPath: path] }, set: { value in change { $0[keyPath: path] = value } })
    }

    private func change(_ edit: (inout EdgePart) -> Void) {
        var next = part
        edit(&next)
        let changed = next
        store.edit { $0.update(layoutID) { $0.controls[edge] = changed } }
    }
}
