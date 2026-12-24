import SwiftUI
import ZonePadCore

/// What one edge of a control pad does, then the name, icon, width and action of one zone. Recreated for each zone, so its state never leaks to another.
struct ZoneInspector: View {
    let store: ConfigStore
    let layoutID: UUID
    let index: Int
    let setSuspended: @MainActor (Bool) -> Void

    @State private var isChoosingIcon = false
    /// Changes when the zone is cleared, so a half-made choice disappears too.
    @State private var clearCount = 0

    private var layouts: [PadLayout] { store.configuration.layouts }
    private var layout: PadLayout? { layouts.first { $0.id == layoutID } }
    private var zone: Zone { layout?.zones[index] ?? Zone() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.large) {
                if let edge = layout?.edge(of: index) {
                    EdgeInspector(store: store, layoutID: layoutID, edge: edge)
                }
                if hasButton { zoneSettings }
            }
            .padding(Theme.Space.large)
        }
    }

    private var hasButton: Bool {
        guard let layout, let edge = layout.edge(of: index) else { return true }
        return layout.controls[edge].kind == .buttons
    }

    @ViewBuilder private var zoneSettings: some View {
        if let edge = layout?.edge(of: index) {
            Text(Strings.buttonTitle(index - edge.firstZone + 1)).font(Theme.Typeface.heading)
        }
        InspectorSection(title: Strings.name) {
            TextBox(title: Strings.name, prompt: zone.automaticTitle(in: layouts), text: name)
        }
        InspectorSection(title: Strings.icon) { iconButton }
        widthChoice
        ActionPicker(
            layouts: layouts, layoutID: layoutID, action: zone.action, setSuspended: setSuspended,
            set: { new in
                change {
                    $0 = Zone(
                        name: new.name, symbol: new.symbol, action: new.action, width: $0.width)
                }
            },
            adjust: { action, group in change(group: group) { $0.action = action } }
        )
        .id(clearCount)
        if zone != Zone(width: zone.width) {
            FilledButton(title: Strings.clearZone, kind: .plain, fillsWidth: true) {
                clearCount += 1
                change { $0 = Zone(width: $0.width) }
            }
        }
    }

    private var iconButton: some View {
        ChoiceButton(isOn: false) {
            isChoosingIcon = true
        } content: {
            HStack(spacing: Theme.Space.medium) {
                ZoneIcon(zone: zone, size: 18)
                Text(zone.symbol == nil ? Strings.automatic : Strings.icon)
            }
        }
        .popover(isPresented: $isChoosingIcon) {
            SymbolPicker(selected: zone.symbol) { symbol in
                change { $0.symbol = symbol }
                isChoosingIcon = false
            }
        }
    }

    @ViewBuilder private var widthChoice: some View {
        if let layout, layout.maxColumns(at: index) > 1 {
            InspectorSection(title: Strings.width) {
                HStack(spacing: Theme.Space.small) {
                    ForEach(1...layout.maxColumns(at: index), id: \.self) { width in
                        ChoiceButton(isOn: layout.columns(of: index) == width, fill: Theme.Palette.ink) {
                            change { $0.width = width }
                        } content: {
                            Text("\(width)")
                        }
                        .accessibilityLabel(Strings.columns(width))
                        .help(Strings.columns(width))
                    }
                }
                if layout.columns(of: index) > 1 {
                    Text(Strings.widthNote)
                        .font(Theme.Typeface.note)
                        .foregroundStyle(Theme.Palette.onWindowMuted)
                }
            }
        }
    }

    private var name: Binding<String> {
        Binding(
            get: { zone.name ?? "" },
            set: { text in
                let short = String(text.prefix(Zone.maxNameLength))
                change(group: "name") { $0.name = short.isEmpty ? nil : short }
            })
    }

    private func change(group: String? = nil, _ edit: (inout Zone) -> Void) {
        var next = zone
        edit(&next)
        let changed = next
        store.edit(group: group.map { "\($0)-\(layoutID)-\(index)" }) {
            $0.update(layoutID) { $0.setZone(index, changed) }
        }
    }
}
