import SnugbarCore
import SwiftUI

/// Places one view per visible zone, in order, each as wide as the shape says.
struct ZoneGrid: Layout {
    let shape: PadShape
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, index) in zip(subviews, shape.visibleZones) {
            let frame = Self.frame(of: index, in: bounds, shape: shape, spacing: spacing)
            view.place(at: frame.origin, proposal: ProposedViewSize(frame.size))
        }
    }

    static func frame(of index: Int, in bounds: CGRect, shape: PadShape, spacing: CGFloat) -> CGRect {
        let columns = CGFloat(shape.grid.columns)
        let rows = CGFloat(shape.grid.rows)
        let width = (bounds.width - spacing * (columns - 1)) / columns
        let height = (bounds.height - spacing * (rows - 1)) / rows
        let span = CGFloat(shape.widths[index])
        return CGRect(
            x: bounds.minX + CGFloat(index % shape.grid.columns) * (width + spacing),
            y: bounds.minY + CGFloat(index / shape.grid.columns) * (height + spacing),
            width: width * span + spacing * (span - 1), height: height)
    }
}
