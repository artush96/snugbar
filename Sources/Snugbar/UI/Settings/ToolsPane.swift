import SnugbarCore
import SwiftUI

/// Every part of the app with its switch.
struct ToolsPane: View {
    let model: PadModel
    let place: SettingsPlace
    let setPadEnabled: @MainActor (Bool) -> Void

    private var store: ConfigStore { model.store }

    var body: some View {
        SettingsForm(pane: .tools) {
            Section {
                row(
                    .pad, Strings.trackpadPad, Strings.toolPadNote, symbol: "rectangle.grid.3x2",
                    isOn: Binding(get: { model.isEnabled }, set: { setPadEnabled($0) }))
                row(
                    .saving, Strings.historyTitle, Strings.toolHistoryNote, symbol: "list.clipboard",
                    isOn: store.binding(\.clipboard.isOn))
                row(
                    .keepAwake, Strings.keepAwake, Strings.toolAwakeNote,
                    symbol: SettingsPane.keepAwake.symbol, isOn: store.binding(\.awake.isOn))
            } footer: {
                FormNote(Strings.toolsFooter)
            }
        }
    }

    private func row(
        _ pane: SettingsPane, _ title: String, _ note: String, symbol: String, isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: Theme.Space.medium) {
            Image(systemName: symbol)
                .font(Theme.Typeface.smallIcon)
                .frame(width: Theme.Size.rowIcon)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(note).font(.subheadline).foregroundStyle(Theme.Palette.onWindowMuted)
            }
            Spacer(minLength: Theme.Space.medium)
            Button(Strings.toolSettings) { place.pane = pane }
                .accessibilityLabel(Strings.settings(of: title))
            Toggle(title, isOn: isOn).labelsHidden().tint(Theme.Palette.switchOn)
        }
    }
}
