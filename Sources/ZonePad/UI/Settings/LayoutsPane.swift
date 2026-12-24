import SwiftUI
import ZonePadCore

/// The layouts in swiping order, the chosen one drawn as a trackpad, and a panel that changes it.
struct LayoutsPane: View {
    let store: ConfigStore
    let place: SettingsPlace
    let setSuspended: @MainActor (Bool) -> Void
    @State private var layoutID: UUID?
    @State private var zone: Int
    @State private var imported: [PadLayout] = []
    @State private var isReviewing = false
    @State private var transferProblem: String?

    init(
        store: ConfigStore, startLayout: UUID, zone: Int = 0, place: SettingsPlace,
        setSuspended: @escaping @MainActor (Bool) -> Void
    ) {
        self.store = store
        self.place = place
        self.setSuspended = setSuspended
        _layoutID = State(initialValue: place.layoutID ?? startLayout)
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
            editor.frame(maxWidth: .infinity, maxHeight: .infinity)
            inspector
                .frame(width: Theme.Size.inspector)
                .frame(maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.panel))
                .modifier(Glass(shape: RoundedRectangle(cornerRadius: Theme.Radius.panel)))
                .padding(Theme.Size.panelMargin)
        }
        .onChange(of: place.layoutID, initial: true) {
            guard let id = place.layoutID else { return }
            layoutID = id
            zone = 0
            place.layoutID = nil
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

    private var editor: some View {
        VStack(spacing: Theme.Space.medium) {
            HStack(alignment: .top) {
                PageHeader(pane: .layouts)
                undoButtons
            }
            .padding(.horizontal, Theme.Space.large)
            LayoutStrip(
                store: store, selected: layout.id,
                select: { layoutID = $0 },
                addGrid: { add(PadLayout(name: Strings.newLayout)) },
                addControls: { add(PadLayout.controlPad.copy(named: Strings.newControlPad)) },
                addClips: { add(.clips) },
                importFile: importFile,
                exportAll: { export(store.configuration.layouts, name: Strings.exportName) })
            ScrollView {
                VStack(spacing: Theme.Space.medium) {
                    ZoneBoard(
                        layout: layout, layouts: store.configuration.layouts, selected: selectedZone,
                        select: {
                            zone = $0
                            place.subject = .place
                        },
                        swap: { first, second in
                            let id = layout.id
                            store.edit { $0.update(id) { $0.swapZones(first, second) } }
                            zone = second
                        })
                    Text(layout.style == .grid ? Strings.zonesHint : Strings.controlsHint)
                        .font(Theme.Typeface.note)
                        .foregroundStyle(Theme.Palette.onWindowMuted)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, Theme.Space.large)
                .padding(.bottom, Theme.Space.large)
            }
        }
        .padding(.top, Theme.Space.large)
    }

    private var undoButtons: some View {
        HStack(spacing: 0) {
            undoButton(Strings.undo, "arrow.uturn.backward", isOn: store.canUndo, action: store.undo)
                .keyboardShortcut("z", modifiers: .command)
            undoButton(Strings.redo, "arrow.uturn.forward", isOn: store.canRedo, action: store.redo)
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        .modifier(Glass(shape: Capsule(), isInteractive: true))
    }

    private func undoButton(
        _ title: String, _ symbol: String, isOn: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: Theme.Size.hitTarget, height: Theme.Size.undoHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isOn)
        .opacity(isOn ? 1 : 0.4)
        .accessibilityLabel(title)
        .help(title)
    }

    private var inspector: some View {
        VStack(spacing: 0) {
            Segments(
                title: Strings.inspectorSubject, values: SettingsPlace.Subject.allCases,
                selection: Bindable(place).subject
            ) { subject in
                switch subject {
                case .place: Text(layout.style == .grid ? Strings.buttonSubject : Strings.placeSubject)
                case .layout: Text(Strings.layoutSubject)
                }
            }
            .padding([.horizontal, .top], Theme.Space.medium)
            switch place.subject {
            case .place:
                ZoneInspector(
                    store: store, layoutID: layout.id, index: selectedZone, setSuspended: setSuspended
                )
                .id("\(layout.id)-\(selectedZone)")
            case .layout:
                LayoutInspector(
                    store: store, layout: layout,
                    duplicate: { add(layout.copy(named: Strings.copyName(layout.name))) },
                    export: { export([layout], name: layout.name) },
                    showAlwaysOn: { place.pane = .pad }
                )
                .id(layout.id)
            }
        }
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
                    isSelected
                        ? Theme.Palette.ink
                        : slider == .off ? Theme.Palette.onWindowMuted : Theme.Palette.onWindow
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    isSelected ? Theme.Palette.accent : slider == .off ? .clear : Theme.Palette.zoneOnWindow,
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
                .foregroundStyle(isSelected ? Theme.Palette.ink : Theme.Palette.onWindow)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(isSelected ? Theme.Palette.accent : Theme.Palette.zoneOnWindow, in: shape)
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
            VStack(spacing: Theme.Space.small) {
                ZoneIcon(zone: zone, size: 24)
                Text(zone.title(in: layouts)).font(Theme.Typeface.label)
                    .lineLimit(layout.style == .grid ? 2 : 1)
                    .multilineTextAlignment(.center)
            }
            ZoneIcon(zone: zone, size: 24)
        }
        .help(zone.title(in: layouts))
        .foregroundStyle(
            index == selected
                ? Theme.Palette.ink
                : zone.action == nil ? Theme.Palette.onWindowMuted : Theme.Palette.onWindow
        )
        .padding(Theme.Space.medium)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            index == selected ? Theme.Palette.accent : Theme.Palette.zoneOnWindow,
            in: RoundedRectangle(cornerRadius: Theme.Radius.zone)
        )
        .contentShape(Rectangle())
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
