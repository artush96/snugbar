import SwiftUI
import ZonePadCore

/// Arranges a control pad as it lies on the trackpad. Used by the pad on screen and by the editor.
struct ControlPadFrame<Buttons: View, Slider: View, Trackpad: View>: View {
    let controls: ControlPad
    let spacing: CGFloat
    @ViewBuilder let buttons: Buttons
    @ViewBuilder let slider: (PadEdge) -> Slider
    @ViewBuilder let trackpad: Trackpad

    var body: some View {
        GeometryReader { area in
            VStack(spacing: spacing) {
                buttons.frame(height: area.size.height * ControlPadShape.topHeight)
                HStack(spacing: spacing) {
                    side(.left, area.size.width)
                    trackpad
                    side(.right, area.size.width)
                }
            }
        }
    }

    @ViewBuilder private func side(_ edge: PadEdge, _ width: CGFloat) -> some View {
        if controls.slider(on: edge) != .off {
            slider(edge).frame(width: width * ControlPadShape.sideWidth)
        }
    }
}
