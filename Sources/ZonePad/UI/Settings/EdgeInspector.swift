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
            HStack(spacing: Theme.Space.small) {
                ForEach(EdgePart.Kind.allCases, id: \.self) { kind in
                    ChoiceButton(isOn: part.kind == kind, fill: Theme.Palette.ink) {
                        change { $0.kind = kind }
                    } content: {
                        Text(kind.title)
                    }
                }
            }
            if part.kind == .off { note(Strings.offNote) }
        }
        switch part.kind {
        case .off: EmptyView()
        case .slider:
            InspectorSection(title: Strings.slides) {
                ForEach(EdgeSlider.functions, id: \.self) { slider in
                    ChoiceButton(isOn: part.slider == slider, fill: Theme.Palette.ink) {
                        change { $0.slider = slider }
                    } content: {
                        Label(slider.title, systemImage: slider.symbol)
                    }
                }
                if part.slider == .media { note(Strings.mediaNote) }
                note(Strings.cancelNote)
            }
            if part.slider == .media {
                InspectorSection(title: Strings.skipButtons) {
                    HStack(spacing: Theme.Space.small) {
                        ForEach(EdgePart.skips, id: \.self) { seconds in
                            ChoiceButton(isOn: part.skip == seconds, fill: Theme.Palette.ink) {
                                change { $0.skip = seconds }
                            } content: {
                                Text(seconds == 0 ? Strings.off : Strings.seconds(seconds))
                            }
                        }
                    }
                    if part.skip > 0 { note(Strings.skipNote) }
                }
            }
        case .buttons:
            InspectorSection(title: Strings.buttonCount) {
                HStack(spacing: Theme.Space.small) {
                    ForEach(1...PadEdge.maxButtons, id: \.self) { count in
                        ChoiceButton(isOn: part.buttons == count, fill: Theme.Palette.ink) {
                            change { $0.buttons = count }
                        } content: {
                            Text("\(count)")
                        }
                    }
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

    private func change(_ edit: (inout EdgePart) -> Void) {
        var next = part
        edit(&next)
        let changed = next
        store.edit { $0.update(layoutID) { $0.controls[edge] = changed } }
    }
}
