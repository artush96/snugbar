import SnugbarCore
import SwiftUI

/// Puts a skip button at each end of a media slider: back at the left or bottom, forward at the right or top.
struct SkipFrame<Slider: View, End: View>: View {
    let edge: PadEdge
    let seconds: Int
    let spacing: CGFloat
    @ViewBuilder let slider: Slider
    /// Draws the button with this symbol.
    @ViewBuilder let end: (String) -> End

    var body: some View {
        if seconds == 0 {
            slider
        } else {
            GeometryReader { area in
                if edge.isHorizontal {
                    let length = area.size.width * ControlPadShape.skipLength(on: edge)
                    HStack(spacing: spacing) {
                        end("gobackward.\(seconds)").frame(width: length)
                        slider
                        end("goforward.\(seconds)").frame(width: length)
                    }
                } else {
                    let length = area.size.height * ControlPadShape.skipLength(on: edge)
                    VStack(spacing: spacing) {
                        end("goforward.\(seconds)").frame(height: length)
                        slider
                        end("gobackward.\(seconds)").frame(height: length)
                    }
                }
            }
        }
    }
}
