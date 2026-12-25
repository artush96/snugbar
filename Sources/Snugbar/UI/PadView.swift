import SnugbarCore
import SwiftUI

/// The grid of zones, large in the overlay and small in the menu.
struct PadView: View {
    enum Style { case overlay, preview }

    let layout: PadLayout
    let layouts: [PadLayout]
    let highlighted: Int?
    var style = Style.overlay
    var slidingEdge: PadEdge?
    var levels: [EdgeSlider: Double] = [:]
    var media: MediaTime?
    var slideCancel: PadModel.SlideCancel?
    /// For buttons that paste copies. Nil shows only their names.
    var copies: [Clip]?

    var body: some View {
        if layout.style == .controls {
            ControlPadFrame(controls: layout.controls, spacing: gap) { edge in
                if layout.controls[edge].kind == .buttons {
                    buttons(on: edge)
                } else {
                    slider(on: edge)
                }
            } trackpad: {
                if let slideCancel, style == .overlay {
                    CancelSlideView(state: slideCancel)
                } else {
                    RoundedRectangle(
                        cornerRadius: style == .overlay ? Theme.Radius.zone : Theme.Radius.control / 2
                    )
                    .fill(Theme.Palette.trackpadArea)
                    .accessibilityElement()
                    .accessibilityLabel(Strings.trackpadArea)
                }
            }
        } else {
            // No button can run during a slide, so they step back.
            buttons(on: nil).opacity(slideCancel == nil ? 1 : 0.15).overlay {
                if let slideCancel, style == .overlay {
                    CancelSlideView(state: slideCancel)
                        .padding(.horizontal, Theme.Size.cancelInset.width)
                        .padding(.vertical, Theme.Size.cancelInset.height)
                }
            }
        }
    }

    private func slider(on edge: PadEdge) -> some View {
        let slider = layout.controls.slider(on: edge)
        let isActive = edge == slidingEdge
        let isLarge = style == .overlay
        return SkipFrame(edge: edge, seconds: layout.controls.skip(on: edge), spacing: gap) {
            SliderCell(
                slider: slider, level: slider == .media ? media?.share : levels[slider],
                time: slider == .media && style == .overlay ? Strings.mediaTime(media) : nil,
                isHorizontal: edge.isHorizontal, isActive: isActive, isLarge: isLarge)
        } end: { symbol in
            Image(systemName: symbol)
                .font(.system(size: isLarge ? 20 : 12))
                .foregroundStyle(Theme.Palette.onPad)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    isLarge ? Theme.Palette.zone : Theme.Palette.zoneRaised,
                    in: RoundedRectangle(cornerRadius: isLarge ? Theme.Radius.zone : Theme.Radius.control / 2)
                )
                .accessibilityLabel(
                    Strings.skipTitle(layout.controls.skip(on: edge), forward: symbol.hasPrefix("goforward")))
        }
    }

    private func buttons(on edge: PadEdge?) -> some View {
        let shape = layout.shape(on: edge)
        let first = edge?.firstZone ?? 0
        return ZoneGrid(shape: shape, spacing: gap) {
            ForEach(shape.visibleZones, id: \.self) { place in
                let zone = layout.zones[first + place]
                ZoneCell(
                    zone: zone, title: zone.title(in: layouts), copy: ZoneCell.Copy(zone, from: copies),
                    isHighlighted: first + place == highlighted, isLarge: style == .overlay)
            }
        }
    }

    private var gap: CGFloat { style == .overlay ? Theme.Space.small : Theme.Space.small / 2 }
}

/// A slider of a control pad, filled up to the current level.
struct SliderCell: View {
    let slider: EdgeSlider
    let level: Double?
    let time: String?
    let isHorizontal: Bool
    let isActive: Bool
    let isLarge: Bool

    var body: some View {
        ZStack {
            isLarge ? Theme.Palette.zone : Theme.Palette.zoneRaised
            fill.foregroundStyle(isActive ? Theme.Palette.accent : Theme.Palette.sliderFill)
            content.foregroundStyle(Theme.Palette.onPad)
            // Dark on the bright part, so it stays readable wherever the fill ends.
            if isActive { content.foregroundStyle(Theme.Palette.ink).mask { fill } }
        }
        .clipShape(RoundedRectangle(cornerRadius: isLarge ? Theme.Radius.zone : Theme.Radius.control / 2))
        .animation(.snappy(duration: 0.15), value: level)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(slider.title)
        .accessibilityValue(time ?? level.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "")
    }

    private var fill: some View {
        GeometryReader { area in
            let share = level ?? 0
            Rectangle()
                .frame(
                    width: isHorizontal ? area.size.width * share : nil,
                    height: isHorizontal ? nil : area.size.height * share
                )
                .frame(
                    maxWidth: .infinity, maxHeight: .infinity, alignment: isHorizontal ? .leading : .bottom)
        }
    }

    private var content: some View {
        let stack =
            isHorizontal
            ? AnyLayout(HStackLayout(spacing: Theme.Space.small))
            : AnyLayout(VStackLayout(spacing: Theme.Space.small))
        return stack {
            Image(systemName: slider.symbol).font(.system(size: isLarge ? 20 : 12))
            if let time {
                Text(time)
                    .font(Theme.Typeface.label.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .padding(Theme.Space.small / 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ZoneCell: View {
    enum Copy {
        case clip(Clip)
        /// The history has fewer copies than this button needs.
        case missing

        /// Nil for a button that doesn't paste a copy, and while the copies aren't known.
        init?(_ zone: Zone, from copies: [Clip]?) {
            guard case .pasteCopy(let number) = zone.action, let copies else { return nil }
            self = copies.indices.contains(number - 1) ? .clip(copies[number - 1]) : .missing
        }
    }

    let zone: Zone
    let title: String
    let copy: Copy?
    let isHighlighted: Bool
    let isLarge: Bool

    var body: some View {
        // Buttons at a side can be too low for a title.
        ViewThatFits(in: .vertical) {
            if case .clip(let clip) = copy {
                ClipCell(clip: clip)
            } else if zone.action != nil {
                if isLarge {
                    VStack(spacing: Theme.Space.small) {
                        icon
                        Text(title)
                            .font(Theme.Typeface.label)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, Theme.Space.small / 2)
                    }
                }
                icon
            }
        }
        .foregroundStyle(isHighlighted ? Theme.Palette.ink : Theme.Palette.onPad)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            fill, in: RoundedRectangle(cornerRadius: isLarge ? Theme.Radius.zone : Theme.Radius.control / 2)
        )
        .opacity(isEmpty ? 0.4 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private var isEmpty: Bool { if case .missing = copy { true } else { zone.action == nil } }
    private var label: String { if case .clip(let clip) = copy { clip.label } else { title } }

    private var icon: some View { ZoneIcon(zone: zone, size: isLarge ? 26 : 15) }

    private var fill: Color {
        if isHighlighted { return Theme.Palette.accent }
        return isLarge ? Theme.Palette.zone : Theme.Palette.zoneRaised
    }
}

/// A copy on a button: its picture, or as much of its text as fits.
private struct ClipCell: View {
    let clip: Clip

    var body: some View {
        VStack(spacing: Theme.Space.small) {
            if clip.type != .text { ClipPicture(clip: clip, size: Theme.Size.padPicture) }
            Text(clip.label)
                .font(Theme.Typeface.note)
                .lineLimit(clip.type == .text ? 5 : 2)
                .multilineTextAlignment(clip.type == .text ? .leading : .center)
        }
        .padding(Theme.Space.small)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The layout's name and one dot per layout. Shown only when there is something to swipe to.
struct LayoutHeader: View {
    let layouts: [PadLayout]
    let index: Int

    var body: some View {
        HStack(spacing: Theme.Space.medium) {
            Text(layouts[index].name).font(Theme.Typeface.label).lineLimit(1)
            LayoutDots(count: layouts.count, index: index)
        }
        .foregroundStyle(Theme.Palette.onPad)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Strings.layoutPosition(layouts[index].name, index + 1, layouts.count))
    }
}

/// One dot per layout, the current one bright.
struct LayoutDots: View {
    let count: Int
    let index: Int?

    var body: some View {
        HStack(spacing: Theme.Space.small / 2) {
            ForEach(0..<count, id: \.self) { dot in
                Circle()
                    .fill(dot == index ? Theme.Palette.accent : Theme.Palette.zoneRaised)
                    .frame(width: Theme.Size.dot, height: Theme.Size.dot)
            }
        }
    }
}
