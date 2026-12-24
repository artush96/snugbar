import SnugbarCore
import SwiftUI

/// Arranges a control pad as it lies on the trackpad. Used by the pad on screen and by the editor.
struct ControlPadFrame<Edge: View, Trackpad: View>: View {
    let controls: ControlPad
    let spacing: CGFloat
    /// The editor also shows edges that are off, so they can be chosen.
    var showsOff = false
    @ViewBuilder let edge: (PadEdge) -> Edge
    @ViewBuilder let trackpad: Trackpad

    var body: some View {
        GeometryReader { area in
            VStack(spacing: spacing) {
                part(.top, area.size)
                HStack(spacing: spacing) {
                    part(.left, area.size)
                    trackpad.frame(maxWidth: .infinity, maxHeight: .infinity)
                    part(.right, area.size)
                }
                part(.bottom, area.size)
            }
        }
    }

    @ViewBuilder private func part(_ place: PadEdge, _ size: CGSize) -> some View {
        let kind = controls[place].kind
        if kind != .off || showsOff {
            let share = ControlPadShape.thickness(of: place, kind == .off ? .slider : kind)
            edge(place).frame(
                width: place.isHorizontal ? nil : size.width * share,
                height: place.isHorizontal ? size.height * share : nil)
        }
    }
}
