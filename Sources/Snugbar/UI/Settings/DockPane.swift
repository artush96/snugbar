import SnugbarCore
import SwiftUI

struct DockPane: View {
    let store: ConfigStore
    let tools: ToolHost

    private var settings: DockSettings { store.settings.dock }

    var body: some View {
        SettingsForm(pane: .dock) {
            Section {
                SettingSwitch(
                    title: Strings.dockUse, note: Strings.dockUseNote, isOn: store.binding(\.dock.isOn))
            }
            if settings.isOn { options }
        }
    }

    @ViewBuilder private var options: some View {
        Section {
            SettingSwitch(
                title: Strings.dockHideApple, note: Strings.dockHideAppleNote,
                isOn: store.binding(\.dock.hidesAppleDock))
            if tools.dock?.hasFailed == true { Notice(text: Strings.dockHideFailed) }
        } footer: {
            FormNote(Strings.dockEscape)
        }
        Section {
            SettingChoice(
                title: Strings.dockHiding, note: Strings.dockHidingNote, values: DockHiding.allCases,
                isMenu: true, selection: store.binding(\.dock.hiding)
            ) { Text(Strings.title(of: $0)) }
            SettingChoice(
                title: Strings.dockHover, values: DockHover.allCases, selection: store.binding(\.dock.hover)
            ) { Text(Strings.title(of: $0)) }
            Slider(value: store.binding(\.dock.size), in: DockSettings.sizes) { Text(Strings.dockSize) }
            SettingSwitch(
                title: Strings.dockBadges, note: Strings.dockBadgesNote,
                isOn: store.binding(\.dock.showsBadges))
        }
        Section {
            ForEach(
                settings.widgets + DockWidget.allCases.filter { !settings.widgets.contains($0) }, id: \.self
            ) { row($0) }
        } header: {
            Text(Strings.dockWidgets)
        } footer: {
            FormNote(Strings.dockWidgetsNote)
        }
        Section {
            LabeledContent {
                Button(Strings.dockAdd) { tools.dock?.addSpace() }
            } label: {
                SettingLabel(title: Strings.dockAddSpace)
            }
            LabeledContent {
                Button(Strings.dockRead) { tools.dock?.readAppleDock() }
            } label: {
                SettingLabel(title: Strings.dockReadAgain, note: Strings.dockReadNote)
            }
        } header: {
            Text(Strings.dockItems)
        } footer: {
            FormNote(Strings.dockItemsNote)
        }
    }

    private func row(_ widget: DockWidget) -> some View {
        let place = settings.widgets.firstIndex(of: widget)
        let missing = widget.tool.flatMap { store.settings.isOn($0) ? nil : $0 }
        return HStack(spacing: Theme.Space.medium) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Strings.title(of: widget))
                if let missing {
                    Text(Strings.dockNeeds(missing)).font(.subheadline)
                        .foregroundStyle(Theme.Palette.onWindowMuted)
                }
            }
            Spacer()
            if let place {
                move(widget, from: place, by: -1, Strings.moveUp, "chevron.up").disabled(place == 0)
                move(widget, from: place, by: 1, Strings.moveDown, "chevron.down")
                    .disabled(place == settings.widgets.count - 1)
            }
            Toggle(
                Strings.title(of: widget),
                isOn: Binding(
                    get: { place != nil },
                    set: { isOn in
                        store.edit {
                            $0.settings.dock.widgets.removeAll { $0 == widget }
                            if isOn { $0.settings.dock.widgets.append(widget) }
                        }
                    })
            )
            .labelsHidden()
            .tint(Theme.Palette.switchOn)
        }
    }

    private func move(
        _ widget: DockWidget, from place: Int, by step: Int, _ title: String, _ symbol: String
    ) -> some View {
        Button("\(title) \(Strings.title(of: widget))", systemImage: symbol) {
            store.edit {
                guard $0.settings.dock.widgets.indices.contains(place + step) else { return }
                $0.settings.dock.widgets.swapAt(place, place + step)
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }
}
