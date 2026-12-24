import SnugbarCore
import SwiftUI

/// The layouts from left to right, as swiping goes through them.
struct LayoutStrip: View {
    let store: ConfigStore
    let selected: UUID
    let select: (UUID) -> Void
    let addGrid: () -> Void
    let addControls: () -> Void
    let addClips: () -> Void
    let importFile: () -> Void
    let exportAll: () -> Void

    private var configuration: Configuration { store.configuration }

    var body: some View {
        HStack(spacing: Theme.Space.small) {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Space.small) {
                        ForEach(configuration.layouts) { layout in
                            LayoutTile(
                                layout: layout, isAlwaysOn: configuration.alwaysOnLayout?.id == layout.id,
                                isSelected: layout.id == selected, select: { select(layout.id) }
                            )
                            .draggable(DragItem.layout(layout.id).text)
                            .modifier(LayoutDrop { move($0, toPlaceOf: layout.id) })
                            .contextMenu { moveButtons(for: layout.id) }
                            .accessibilityActions { moveButtons(for: layout.id) }
                        }
                    }
                    .padding(2)
                }
                .onChange(of: selected, initial: true) { reader.scrollTo(selected) }
            }
            .fixedSize(horizontal: false, vertical: true)
            addMenu
        }
        .padding(.horizontal, Theme.Space.large)
    }

    private var addMenu: some View {
        Menu {
            Group {
                Button(Strings.newGrid, action: addGrid)
                Button(Strings.newControlPad, action: addControls)
                if !configuration.layouts.contains(where: \.showsCopies) {
                    Button(Strings.newClips, action: addClips)
                }
                Button(Strings.importMenu, action: importFile)
            }
            .disabled(!configuration.canAddLayout)
            Divider()
            Button(Strings.exportAll, action: exportAll)
        } label: {
            Image(systemName: "plus")
                .font(Theme.Typeface.smallIcon)
                .frame(width: Theme.Size.hitTarget, height: Theme.Size.hitTarget)
                .background(Theme.Palette.control, in: Circle())
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(Strings.addLayout)
        .help(Strings.addLayout)
    }

    @ViewBuilder private func moveButtons(for id: UUID) -> some View {
        let layouts = configuration.layouts
        if let index = configuration.index(of: id) {
            if index > 0 { Button(Strings.moveLeft) { move(id, toPlaceOf: layouts[index - 1].id) } }
            if index < layouts.count - 1 {
                Button(Strings.moveRight) { move(id, toPlaceOf: layouts[index + 1].id) }
            }
        }
    }

    private func move(_ id: UUID, toPlaceOf target: UUID) {
        withAnimation(.snappy(duration: 0.2)) { store.edit { $0.move(id, toPlaceOf: target) } }
    }
}

private struct LayoutTile: View {
    let layout: PadLayout
    let isAlwaysOn: Bool
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        VStack(spacing: 3) {
            LayoutPicture(layout: layout)
            Text(layout.name).font(Theme.Typeface.rowChosen).lineLimit(1)
            Text(badge.isEmpty ? " " : badge)
                .font(Theme.Typeface.caption)
                .foregroundStyle(Theme.Palette.onWindowMuted)
                .lineLimit(1)
        }
        .padding(Theme.Space.small)
        .frame(width: Theme.Size.layoutTile)
        .background(isSelected ? Theme.Palette.field : .clear, in: shape)
        .overlay {
            shape.strokeBorder(
                isSelected ? Theme.Palette.emphasis : Theme.Palette.control, lineWidth: isSelected ? 2 : 1)
        }
        .contentShape(shape)
        .onTapGesture(perform: select)
        .help(badge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(layout.name)
        .accessibilityValue(badge)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, select)
    }

    private var badge: String {
        if isAlwaysOn { return Strings.alwaysOnBadge }
        return layout.apps.isEmpty ? "" : Strings.opensIn(layout.apps.map(\.name))
    }
}

/// A tiny drawing of a layout.
private struct LayoutPicture: View {
    let layout: PadLayout

    var body: some View {
        Group {
            if layout.style == .grid {
                buttons(on: nil)
            } else {
                ControlPadFrame(controls: layout.controls, spacing: 2) { edge in
                    if layout.controls[edge].kind == .buttons { buttons(on: edge) } else { cell }
                } trackpad: {
                    Color.clear
                }
            }
        }
        .padding(Theme.Space.small / 2)
        .frame(width: Theme.Size.layoutPicture.width, height: Theme.Size.layoutPicture.height)
        .background(Theme.Palette.trackpad, in: RoundedRectangle(cornerRadius: Theme.Space.small))
    }

    private var cell: some View { RoundedRectangle(cornerRadius: 2).fill(Theme.Palette.zoneOnWindow) }

    private func buttons(on edge: PadEdge?) -> some View {
        let shape = layout.shape(on: edge)
        return ZoneGrid(shape: shape, spacing: 2) {
            ForEach(shape.visibleZones, id: \.self) { _ in cell }
        }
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
