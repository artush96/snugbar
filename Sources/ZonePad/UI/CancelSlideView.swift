import SwiftUI
import ZonePadCore

/// Fills the middle of the pad during a slide: how to cancel it, how long to hold, and that it worked.
struct CancelSlideView: View {
    let state: PadModel.SlideCancel

    var body: some View {
        VStack(spacing: Theme.Space.medium) {
            ZStack {
                Circle().stroke(Theme.Palette.zoneRaised, lineWidth: 4)
                if state == .holding { HoldRing() }
                if state == .done { Circle().stroke(Theme.Palette.accent, lineWidth: 4) }
                Image(systemName: state == .done ? "checkmark" : "xmark").font(Theme.Typeface.heading)
            }
            .frame(width: Theme.Size.cancelRing, height: Theme.Size.cancelRing)
            Text(text).font(Theme.Typeface.label).multilineTextAlignment(.center)
        }
        .foregroundStyle(state == .offered ? Theme.Palette.onPadMuted : Theme.Palette.onPad)
        .padding(Theme.Space.medium)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Palette.trackpadArea, in: RoundedRectangle(cornerRadius: Theme.Radius.zone))
        .overlay {
            if state != .offered {
                RoundedRectangle(cornerRadius: Theme.Radius.zone)
                    .strokeBorder(Theme.Palette.accent, lineWidth: 2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var text: String {
        switch state {
        case .offered: Strings.cancelOffered
        case .holding: Strings.cancelHolding
        case .done: Strings.cancelDone
        }
    }
}

/// Closes in the time the finger must hold.
private struct HoldRing: View {
    @State private var share = 0.0

    var body: some View {
        Circle()
            .trim(from: 0, to: share)
            .stroke(Theme.Palette.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .onAppear { withAnimation(.linear(duration: PadMachine.cancelHold)) { share = 1 } }
    }
}
