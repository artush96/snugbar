import SwiftUI
import ZonePadCore

/// The grid of zones, large in the overlay and small in the menu.
struct PadView: View {
    enum Style { case overlay, preview }

    let layout: PadLayout
    let highlighted: Int?
    var style = Style.overlay

    var body: some View {
        let isLarge = style == .overlay
        Grid(horizontalSpacing: gap, verticalSpacing: gap) {
            ForEach(0..<layout.grid.rows, id: \.self) { row in
                GridRow {
                    ForEach(0..<layout.grid.columns, id: \.self) { column in
                        let index = row * layout.grid.columns + column
                        ZoneCell(
                            zone: layout.zones[index], isHighlighted: index == highlighted, isLarge: isLarge)
                    }
                }
            }
        }
        .padding(isLarge ? Theme.Space.medium : Theme.Space.small)
        .background(
            isLarge ? Theme.Palette.pad : Theme.Palette.zone,
            in: RoundedRectangle(cornerRadius: isLarge ? Theme.Radius.pad : Theme.Radius.zone))
    }

    private var gap: CGFloat { style == .overlay ? Theme.Space.small : Theme.Space.small / 2 }
}

private struct ZoneCell: View {
    let zone: Zone
    let isHighlighted: Bool
    let isLarge: Bool

    var body: some View {
        VStack(spacing: Theme.Space.small) {
            Image(systemName: zone.symbol)
                .font(isLarge ? Theme.Typeface.zoneIcon : Theme.Typeface.smallIcon)
            if isLarge {
                Text(zone.name)
                    .font(Theme.Typeface.label)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
        }
        .foregroundStyle(isHighlighted ? Theme.Palette.ink : Theme.Palette.onPad)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            fill, in: RoundedRectangle(cornerRadius: isLarge ? Theme.Radius.zone : Theme.Radius.control / 2)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(zone.name)
    }

    private var fill: Color {
        if isHighlighted { return Theme.Palette.accent }
        return isLarge ? Theme.Palette.zone : Theme.Palette.zoneRaised
    }
}
