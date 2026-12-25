import SnugbarCore
import SwiftUI

/// What floats over everything: the whole pad, or only the part that was touched.
struct PadOnScreen: View {
    let model: PadModel

    var body: some View {
        if model.store.settings.look == .touched {
            TouchedView(model: model)
        } else {
            OverlayContent(model: model)
        }
    }
}

/// Only the button, slider or layout name in use. Always the same size, so nothing jumps under a moving finger.
struct TouchedView: View {
    let model: PadModel

    var body: some View {
        content
            .padding(Theme.Space.small)
            .frame(width: Theme.Size.touched.width, height: Theme.Size.touched.height)
            .padFrame(scale: model.store.settings.size.scale)
    }

    @ViewBuilder private var content: some View {
        switch model.touch.part {
        case .button(let zone):
            ZoneCell(
                zone: zone, title: zone.title(in: model.layouts),
                copy: ZoneCell.Copy(zone, from: model.copies), isHighlighted: true, isLarge: true)
        case .slider(let slider):
            if let state = model.slideCancel, state != .offered {
                CancelSlideView(state: state)
            } else {
                SliderCell(
                    slider: slider, level: slider == .media ? model.media?.share : model.levels[slider],
                    time: slider == .media
                        ? Strings.mediaTime(model.media) : model.levels[slider].map(Strings.percent),
                    isHorizontal: true, isActive: true, isLarge: true)
            }
        case .skip(let seconds, let forward):
            VStack(spacing: Theme.Space.small) {
                Image(systemName: "\(forward ? "goforward" : "gobackward").\(seconds)")
                    .font(.system(size: 26))
                Text(Strings.skipTitle(seconds, forward: forward)).font(Theme.Typeface.label)
            }
            .foregroundStyle(Theme.Palette.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.Palette.accent, in: RoundedRectangle(cornerRadius: Theme.Radius.zone))
            .accessibilityElement(children: .combine)
        case .layout(let layout):
            VStack(spacing: Theme.Space.medium) {
                Text(layout.name)
                    .font(Theme.Typeface.heading)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
                LayoutDots(count: model.layouts.count, index: model.layouts.firstIndex { $0.id == layout.id })
            }
            .foregroundStyle(Theme.Palette.onPad)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .combine)
        case nil:
            Color.clear
        }
    }
}
