import SwiftUI
import ZonePadCore

/// The grid of zones, large in the overlay and small in the menu.
struct PadView: View {
    enum Style { case overlay, preview }

    let layout: PadLayout
    let layouts: [PadLayout]
    let highlighted: Int?
    var style = Style.overlay

    var body: some View {
        ZoneGrid(shape: layout.shape, spacing: gap) {
            ForEach(layout.shape.visibleZones, id: \.self) { index in
                ZoneCell(
                    zone: layout.zones[index], title: layout.zones[index].title(in: layouts),
                    isHighlighted: index == highlighted, isLarge: style == .overlay)
            }
        }
    }

    private var gap: CGFloat { style == .overlay ? Theme.Space.small : Theme.Space.small / 2 }
}

private struct ZoneCell: View {
    let zone: Zone
    let title: String
    let isHighlighted: Bool
    let isLarge: Bool

    var body: some View {
        VStack(spacing: Theme.Space.small) {
            if zone.action != nil {
                ZoneIcon(zone: zone, size: isLarge ? 26 : 15)
                if isLarge {
                    Text(title)
                        .font(Theme.Typeface.label)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, Theme.Space.small / 2)
                }
            }
        }
        .foregroundStyle(isHighlighted ? Theme.Palette.ink : Theme.Palette.onPad)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            fill, in: RoundedRectangle(cornerRadius: isLarge ? Theme.Radius.zone : Theme.Radius.control / 2)
        )
        .opacity(zone.action == nil ? 0.4 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }

    private var fill: Color {
        if isHighlighted { return Theme.Palette.accent }
        return isLarge ? Theme.Palette.zone : Theme.Palette.zoneRaised
    }
}

/// The layout's name and one dot per layout. Shown only when there is something to swipe to.
struct LayoutHeader: View {
    let layouts: [PadLayout]
    let index: Int

    var body: some View {
        HStack(spacing: Theme.Space.medium) {
            Text(layouts[index].name).font(Theme.Typeface.label).lineLimit(1)
            HStack(spacing: Theme.Space.small / 2) {
                ForEach(layouts.indices, id: \.self) { dot in
                    Circle()
                        .fill(dot == index ? Theme.Palette.accent : Theme.Palette.zoneRaised)
                        .frame(width: Theme.Size.dot, height: Theme.Size.dot)
                }
            }
        }
        .foregroundStyle(Theme.Palette.onPad)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Strings.layoutPosition(layouts[index].name, index + 1, layouts.count))
    }
}
