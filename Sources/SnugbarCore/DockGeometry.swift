import CoreGraphics

/// The edge of the screen the Dock lies at.
public enum DockSide: String, Codable, CaseIterable, Sendable {
    case bottom, left, right
    /// Its icons lie below each other.
    public var isUpright: Bool { self != .bottom }
}

public enum DockScreens: String, Codable, CaseIterable, Sendable { case main, all }

/// Turns "along the edge" and "away from the edge" into places, so the Dock is written only once for all sides. Along is counted from the
/// middle, to the right or downwards. Away is counted from the edge into the screen.
public struct DockGeometry: Equatable, Sendable {
    public let side: DockSide
    /// The part of the screen that is free, counted from below as macOS does.
    public let area: CGRect
    /// Of the whole screen, so a Dock of the Mac at one side doesn't shift ours.
    private let middle: CGFloat

    public init(side: DockSide, screen: CGRect, area: CGRect) {
        self.side = side
        self.area = area
        middle = side.isUpright ? area.midY : screen.midX
    }

    public var length: CGFloat { side.isUpright ? area.height : area.width }

    public func along(_ point: CGPoint) -> CGFloat { side.isUpright ? middle - point.y : point.x - middle }

    public func away(_ point: CGPoint) -> CGFloat {
        switch side {
        case .bottom: point.y - area.minY
        case .left: point.x - area.minX
        case .right: area.maxX - point.x
        }
    }

    public func rect(along start: CGFloat, length: CGFloat, away: CGFloat = 0, depth: CGFloat) -> CGRect {
        switch side {
        case .bottom: CGRect(x: middle + start, y: area.minY + away, width: length, height: depth)
        case .left:
            CGRect(x: area.minX + away, y: middle - start - length, width: depth, height: length)
        case .right:
            CGRect(x: area.maxX - away - depth, y: middle - start - length, width: depth, height: length)
        }
    }

    /// Something that belongs to an icon, beside it and never outside of the screen.
    public func rect(of size: CGSize, beside along: CGFloat, away: CGFloat) -> CGRect {
        let length = side.isUpright ? size.height : size.width
        let depth = side.isUpright ? size.width : size.height
        return Self.keep(
            rect(along: along - length / 2, length: length, away: away, depth: depth), in: area)
    }

    /// What is larger than the area starts at its left and upper side.
    public static func keep(_ rect: CGRect, in area: CGRect) -> CGRect {
        CGRect(
            x: max(min(rect.minX, area.maxX - rect.width), area.minX),
            y: min(max(rect.minY, area.minY), area.maxY - rect.height), width: rect.width, height: rect.height
        )
    }

    /// The same inside of a view, which is counted from above.
    public func point(along: CGFloat, away: CGFloat, in size: CGSize) -> CGPoint {
        switch side {
        case .bottom: CGPoint(x: size.width / 2 + along, y: size.height - away)
        case .left: CGPoint(x: away, y: size.height / 2 + along)
        case .right: CGPoint(x: size.width - away, y: size.height / 2 + along)
        }
    }

    public func size(along: CGFloat, depth: CGFloat) -> CGSize {
        side.isUpright ? CGSize(width: depth, height: along) : CGSize(width: along, height: depth)
    }

    /// A step into the screen, inside of a view.
    public func inward(_ distance: CGFloat) -> CGSize {
        switch side {
        case .bottom: CGSize(width: 0, height: -distance)
        case .left: CGSize(width: distance, height: 0)
        case .right: CGSize(width: -distance, height: 0)
        }
    }
}
