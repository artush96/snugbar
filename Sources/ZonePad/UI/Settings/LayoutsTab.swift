import SwiftUI
import ZonePadCore

struct LayoutsTab: View {
    let store: ConfigStore
    let setSuspended: @MainActor (Bool) -> Void
    @State private var layoutID: UUID?
    @State private var zone: Int
    @State private var imported: [PadLayout] = []
    @State private var isReviewing = false
    @State private var transferProblem: String?

    init(
        store: ConfigStore, startLayout: UUID, zone: Int = 0,
        setSuspended: @escaping @MainActor (Bool) -> Void
    ) {
        self.store = store
        self.setSuspended = setSuspended
        _layoutID = State(initialValue: startLayout)
        _zone = State(initialValue: zone)
    }

    /// Falls back to the first layout, for example after undoing an added one.
    private var layout: PadLayout {
        let layouts = store.configuration.layouts
        return layouts[store.configuration.index(of: layoutID) ?? 0]
    }

    private var selectedZone: Int { layout.owner(of: zone) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: Theme.Size.sidebar)
            ScrollView { editor.padding(Theme.Space.large) }.frame(maxWidth: .infinity)
            ZoneInspector(
                store: store, layoutID: layout.id, index: selectedZone, setSuspended: setSuspended
            )
            .id("\(layout.id)-\(selectedZone)")
            .frame(width: Theme.Size.inspector)
            .background(Theme.Palette.sidebar)
        }
        .sheet(isPresented: $isReviewing) {
            ImportReview(layouts: imported) {
                let new = imported
                store.edit { $0.addImported(new) }
                layoutID = new.first?.id
                zone = 0
            }
        }
        .alert(
            transferProblem ?? "",
            isPresented: Binding(get: { transferProblem != nil }, set: { if !$0 { transferProblem = nil } })
        ) {
            Button(Strings.ok) {}
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: Theme.Space.small) {
            ScrollView {
                VStack(spacing: Theme.Space.small / 2) {
                    ForEach(store.configuration.layouts) { item in
                        LayoutRow(
                            name: item.name, apps: item.apps, isSelected: item.id == layout.id,
                            select: { layoutID = item.id }
                        )
                        .draggable(DragItem.layout(item.id).text)
                        .modifier(LayoutDrop { move($0, toPlaceOf: item.id) })
                        .contextMenu { moveButtons(for: item.id) }
                        .accessibilityActions { moveButtons(for: item.id) }
                    }
                }
                .padding(Theme.Space.medium)
            }
            Text(Strings.orderHint)
                .font(Theme.Typeface.note)
                .foregroundStyle(Theme.Palette.onWindowMuted)
                .padding(.horizontal, Theme.Space.medium)
            FilledButton(title: Strings.addLayout, kind: .primary, fillsWidth: true) {
                add(PadLayout(name: Strings.newLayout))
            }
            .disabled(!store.configuration.canAddLayout)
            .opacity(store.configuration.canAddLayout ? 1 : 0.4)
            .padding(.horizontal, Theme.Space.medium)
            HStack(spacing: Theme.Space.small) {
                ChoiceButton(isOn: false, action: importFile) { Text(Strings.importLayouts) }
                Menu {
                    Button(Strings.exportThis) { export([layout], name: layout.name) }
                    Button(Strings.exportAll) {
                        export(store.configuration.layouts, name: Strings.exportName)
                    }
                } label: {
                    Text(Strings.exportLayouts)
                        .font(Theme.Typeface.label)
                        .frame(maxWidth: .infinity, minHeight: Theme.Size.hitTarget)
                        .background(
                            Theme.Palette.quiet, in: RoundedRectangle(cornerRadius: Theme.Radius.control)
                        )
                        .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
            }
            .padding([.horizontal, .bottom], Theme.Space.medium)
        }
        .background(Theme.Palette.sidebar)
    }

    private func export(_ layouts: [PadLayout], name: String) {
        do {
            try LayoutTransfer.export(layouts, name: name)
        } catch {
            transferProblem = Strings.problem(error)
        }
    }

    private func importFile() {
        do {
            guard let found = try LayoutTransfer.choose() else { return }
            guard store.configuration.hasRoom(for: found.count) else {
                transferProblem = Strings.tooManyLayouts(Configuration.maxLayouts)
                return
            }
            imported = found
            isReviewing = true
        } catch {
            transferProblem = Strings.problem(error)
        }
    }

    @ViewBuilder private func moveButtons(for id: UUID) -> some View {
        let layouts = store.configuration.layouts
        if let index = store.configuration.index(of: id) {
            if index > 0 { Button(Strings.moveUp) { move(id, toPlaceOf: layouts[index - 1].id) } }
            if index < layouts.count - 1 {
                Button(Strings.moveDown) { move(id, toPlaceOf: layouts[index + 1].id) }
            }
        }
    }

    private func move(_ id: UUID, toPlaceOf target: UUID) {
        withAnimation(.snappy(duration: 0.2)) { store.edit { $0.move(id, toPlaceOf: target) } }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: Theme.Space.large) {
            HStack(spacing: Theme.Space.small) {
                TextBox(title: Strings.layoutName, prompt: Strings.layoutName, text: name)
                FilledButton(title: Strings.duplicate, kind: .plain) {
                    add(
                        layout.copy(named: Strings.copyName(layout.name))
                    )
                }
                .disabled(!store.configuration.canAddLayout)
                FilledButton(title: Strings.delete, kind: .plain) {
                    let id = layout.id
                    store.edit { $0.delete(id) }
                }
                .disabled(!store.configuration.canDeleteLayout)
                .opacity(store.configuration.canDeleteLayout ? 1 : 0.4)
            }
            choices(Strings.layoutStyle, PadLayout.Style.allCases, \.style) {
                $0 == .grid ? Strings.styleGrid : Strings.styleControls
            }
            if layout.style == .grid {
                choices(Strings.gridSize, PadGrid.choices, \.grid) { "\($0.columns) × \($0.rows)" }
            } else {
                placeRow
            }
            ZoneBoard(
                layout: layout, layouts: store.configuration.layouts, selected: selectedZone,
                select: { zone = $0 },
                swap: { first, second in
                    let id = layout.id
                    store.edit { $0.update(id) { $0.swapZones(first, second) } }
                    zone = second
                })
            Text(layout.style == .grid ? Strings.zonesHint : Strings.controlsHint).font(Theme.Typeface.note)
                .foregroundStyle(Theme.Palette.onWindowMuted)
            if layout.style == .controls { alwaysOnSwitch }
            LinkedApps(store: store, layout: layout)
        }
    }

    private func choices<Value: Hashable>(
        _ title: String, _ values: [Value], _ path: WritableKeyPath<PadLayout, Value> & Sendable,
        label: @escaping (Value) -> String
    ) -> some View {
        HStack(spacing: Theme.Space.small) {
            Text(title).font(Theme.Typeface.label).frame(width: Theme.Size.rowTitle, alignment: .leading)
            ForEach(values, id: \.self) { value in
                ChoiceButton(isOn: layout[keyPath: path] == value, fill: Theme.Palette.ink) {
                    let id = layout.id
                    store.edit { $0.update(id) { $0[keyPath: path] = value } }
                } content: {
                    Text(label(value))
                }
                .accessibilityLabel("\(title), \(label(value))")
            }
        }
    }

    private var placeRow: some View {
        HStack(spacing: Theme.Space.small) {
            Text(Strings.place).font(Theme.Typeface.label)
                .frame(width: Theme.Size.rowTitle, alignment: .leading)
            ForEach(PadEdge.allCases, id: \.self) { edge in
                ChoiceButton(isOn: layout.edge(of: selectedZone) == edge, fill: Theme.Palette.ink) {
                    zone = edge.firstZone
                } content: {
                    Text(edge.title)
                }
                .accessibilityLabel(Strings.placeTitle(edge.title))
            }
        }
    }

    private var alwaysOnSwitch: some View {
        let id = layout.id
        return SwitchRow(
            title: Strings.alwaysOn, note: Strings.alwaysOnNote,
            isOn: Binding(
                get: { store.settings.alwaysOn == id },
                set: { isOn in store.edit { $0.settings.alwaysOn = isOn ? id : nil } }))
    }

    private var name: Binding<String> {
        let id = layout.id
        return Binding(
            get: { store.configuration.layouts.first { $0.id == id }?.name ?? "" },
            set: { text in store.edit(group: "layout-\(id)") { $0.update(id) { $0.name = text } } })
    }

    private func add(_ layout: PadLayout) {
        let current = self.layout.id
        store.edit { $0.add(layout, after: current) }
        layoutID = layout.id
        zone = 0
    }
}

/// The trackpad drawn as a board of zones that can be chosen and swapped.
private struct ZoneBoard: View {
    let layout: PadLayout
    let layouts: [PadLayout]
    let selected: Int
    let select: (Int) -> Void
    let swap: (Int, Int) -> Void

    private var height: CGFloat {
        guard layout.style == .grid else { return Theme.Size.controlsEditor }
        let rows = CGFloat(layout.grid.rows)
        return rows * Theme.Size.editorRow + (rows - 1) * Theme.Space.small
    }

    var body: some View {
        Group {
            if layout.style == .grid {
                buttons(on: nil)
            } else {
                ControlPadFrame(controls: layout.controls, spacing: Theme.Space.small, showsOff: true) {
                    edge in
                    if layout.controls[edge].kind == .buttons {
                        buttons(on: edge)
                    } else {
                        place(edge)
                    }
                } trackpad: {
                    Text(Strings.trackpadArea)
                        .font(Theme.Typeface.label)
                        .foregroundStyle(Theme.Palette.onWindowMuted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(
                            Theme.Palette.sidebar, in: RoundedRectangle(cornerRadius: Theme.Radius.zone))
                }
            }
        }
        .frame(height: height)
        .padding(Theme.Space.medium)
        .background(Theme.Palette.trackpad, in: RoundedRectangle(cornerRadius: Theme.Radius.pad))
    }

    /// An edge that is a slider or off.
    private func place(_ edge: PadEdge) -> some View {
        let slider = layout.controls.slider(on: edge)
        let isSelected = edge.firstZone == selected
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.zone)
        return SkipFrame(
            edge: edge, seconds: layout.controls.skip(on: edge), spacing: Theme.Space.small
        ) {
            Image(systemName: slider == .off ? "plus" : slider.symbol)
                .font(slider == .off ? Theme.Typeface.smallIcon : Theme.Typeface.zoneIcon)
                .foregroundStyle(
                    isSelected || slider != .off ? Theme.Palette.ink : Theme.Palette.onWindowMuted
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    isSelected ? Theme.Palette.accent : slider == .off ? .clear : Theme.Palette.quiet,
                    in: shape
                )
                .overlay {
                    if slider == .off, !isSelected {
                        shape.strokeBorder(Theme.Palette.fieldEdge, style: StrokeStyle(dash: [5, 4]))
                    }
                }
        } end: { symbol in
            Image(systemName: symbol)
                .font(Theme.Typeface.smallIcon)
                .foregroundStyle(Theme.Palette.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(isSelected ? Theme.Palette.accent : Theme.Palette.quiet, in: shape)
        }
        .contentShape(Rectangle())
        .onTapGesture { select(edge.firstZone) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Strings.placeTitle(edge.title)), \(slider.title)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select(edge.firstZone) }
    }

    private func buttons(on edge: PadEdge?) -> some View {
        let shape = layout.shape(on: edge)
        let first = edge?.firstZone ?? 0
        return ZoneGrid(shape: shape, spacing: Theme.Space.small) {
            ForEach(shape.visibleZones.map { first + $0 }, id: \.self) { index in
                cell(index)
                    .onTapGesture { select(index) }
                    .draggable(DragItem.zone(index).text)
                    .dropDestination(for: String.self) { items, _ in
                        guard case .zone(let from) = items.first.flatMap(DragItem.init), from != index else {
                            return false
                        }
                        swap(from, index)
                        return true
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(layout.zones[index].title(in: layouts))
                    .accessibilityAddTraits(index == selected ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { select(index) }
            }
        }
    }

    private func cell(_ index: Int) -> some View {
        let zone = layout.zones[index]
        // Buttons at a side can be too low for a title.
        return ViewThatFits(in: .vertical) {
            VStack(alignment: .leading) {
                ZoneIcon(zone: zone, size: 24)
                Spacer(minLength: Theme.Space.small)
                Text(zone.title(in: layouts)).font(Theme.Typeface.label)
                    .lineLimit(layout.style == .grid ? 2 : 1)
            }
            ZoneIcon(zone: zone, size: 24).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .help(zone.title(in: layouts))
        .foregroundStyle(zone.action == nil ? Theme.Palette.onWindowMuted : Theme.Palette.ink)
        .padding(Theme.Space.medium)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            index == selected ? Theme.Palette.accent : Theme.Palette.quiet,
            in: RoundedRectangle(cornerRadius: Theme.Radius.zone)
        )
        .contentShape(Rectangle())
    }
}

private struct LayoutRow: View {
    /// More than this would squeeze the name.
    private static let shownApps = 3

    let name: String
    let apps: [LinkedApp]
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.small) {
            Image(systemName: "line.3.horizontal")
            Text(name).lineLimit(1)
            Spacer(minLength: 0)
            ForEach(apps.prefix(Self.shownApps)) {
                AppIcon(bundleID: $0.bundleID, size: Theme.Size.smallIcon)
            }
        }
        .font(isSelected ? Theme.Typeface.label : Theme.Typeface.body)
        .foregroundStyle(isSelected ? Theme.Palette.onPad : Theme.Palette.ink)
        .padding(.horizontal, Theme.Space.medium)
        .frame(maxWidth: .infinity, minHeight: Theme.Size.hitTarget, alignment: .leading)
        .background(
            isSelected ? Theme.Palette.ink : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.control)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(apps.isEmpty ? "" : Strings.opensIn(apps.map(\.name)))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, select)
    }
}

/// Accepts a dragged layout and outlines the row it would land on.
private struct LayoutDrop: ViewModifier {
    let accept: (UUID) -> Void
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isTargeted {
                    RoundedRectangle(cornerRadius: Theme.Radius.control)
                        .strokeBorder(Theme.Palette.accent, lineWidth: 3)
                }
            }
            .dropDestination(for: String.self) { items, _ in
                guard case .layout(let id) = items.first.flatMap(DragItem.init) else { return false }
                accept(id)
                return true
            } isTargeted: {
                isTargeted = $0
            }
    }
}

/// What is being dragged, written as text so a zone can't be dropped on a layout or the reverse.
enum DragItem: Equatable {
    case zone(Int)
    case layout(UUID)

    var text: String {
        switch self {
        case .zone(let index): "zonepad-zone:\(index)"
        case .layout(let id): "zonepad-layout:\(id.uuidString)"
        }
    }

    init?(_ text: String) {
        let parts = text.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        switch parts[0] {
        case "zonepad-zone":
            guard let index = Int(parts[1]) else { return nil }
            self = .zone(index)
        case "zonepad-layout":
            guard let id = UUID(uuidString: parts[1]) else { return nil }
            self = .layout(id)
        default: return nil
        }
    }
}
