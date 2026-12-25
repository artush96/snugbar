import AppKit
import SnugbarCore
import SwiftUI

/// A window that floats over everything, takes no clicks and never takes focus.
@MainActor
final class OverlayPanel {
    private let model: PadModel
    private lazy var panel = makePanel()

    init(model: PadModel) {
        self.model = model
        follow()
    }

    var isVisible: Bool { panel.isVisible }
    var frame: NSRect { panel.frame }

    private func follow() {
        let isVisible = withObservationTracking {
            switch model.store.settings.look {
            case .full: model.isPadVisible
            case .touched: model.touch.isVisible
            case .nothing: false
            }
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
        isVisible ? show() : panel.orderOut(nil)
    }

    private func show() {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? .main,
            let view = panel.contentView
        else { return }
        let size = view.fittingSize
        let origin = Self.origin(
            for: size, position: model.store.settings.position, pointer: pointer, area: screen.visibleFrame)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
    }

    /// `size` includes the empty margin that leaves room for the shadow.
    static func origin(for size: CGSize, position: PadPosition, pointer: CGPoint, area: CGRect) -> CGPoint {
        let room = Theme.Size.shadowRoom
        let centred = CGPoint(
            x: area.midX - size.width / 2, y: area.minY + Theme.Size.padBottomMargin - room)
        guard position == .pointer else { return centred }
        var x = pointer.x + Theme.Size.padPointerGap - room
        if x + size.width - room > area.maxX { x = pointer.x - Theme.Size.padPointerGap - size.width + room }
        x = min(max(x, area.minX - room), area.maxX - size.width + room)
        let y = min(
            max(pointer.y - size.height / 2, area.minY - room), area.maxY - size.height + room)
        return CGPoint(x: x, y: y)
    }

    private func makePanel() -> NSPanel {
        let view = NSHostingView(rootView: PadOnScreen(model: model))
        view.frame.size = view.fittingSize
        let panel = NSPanel(
            contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: true)
        panel.contentView = view
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }
}

struct OverlayContent: View {
    let model: PadModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if model.layouts.count > 1, !model.isAlwaysOn {
                LayoutHeader(layouts: model.layouts, index: model.layoutIndex)
                    .frame(height: Theme.Size.padHeader)
                    .padding(.top, Theme.Space.small / 2)
            }
            ZStack {
                PadView(
                    layout: model.layout, layouts: model.layouts, highlighted: model.highlighted,
                    slidingEdge: model.slidingEdge, levels: model.levels, media: model.media,
                    slideCancel: model.slideCancel, copies: model.copies
                )
                .padding(Theme.Space.medium)
                .id(model.layout.id)
                .transition(slide)
            }
            .frame(width: Theme.Size.pad.width, height: Theme.Size.pad.height)
            .clipped()
            .overlay(alignment: .leading) { EdgeBar(edge: .left, model: model) }
            .overlay(alignment: .trailing) { EdgeBar(edge: .right, model: model) }
            .animation(
                reduceMotion || !model.isPadVisible ? nil : .snappy(duration: 0.22), value: model.layout.id)
        }
        .padFrame(scale: model.store.settings.size.scale)
    }

    private var slide: AnyTransition {
        .push(from: model.lastStep > 0 ? .trailing : .leading)
    }
}

/// Marks an edge that works as a slider. Shows what it changes while a finger slides.
private struct EdgeBar: View {
    let edge: PadEdge
    let model: PadModel

    var body: some View {
        // A control pad brings its own sliders.
        let slider = model.layout.style == .grid ? model.store.settings.slider(on: edge) : .off
        let isActive = model.slidingEdge == edge
        if slider != .off {
            HStack(spacing: Theme.Space.small) {
                if edge == .right, isActive { icon(slider) }
                Capsule()
                    .fill(isActive ? Theme.Palette.accent : Theme.Palette.onPadMuted)
                    .frame(width: Theme.Size.edgeBar.width, height: Theme.Size.edgeBar.height)
                if edge == .left, isActive { icon(slider) }
            }
            .padding(.horizontal, (Theme.Space.medium - Theme.Size.edgeBar.width) / 2)
        }
    }

    private func icon(_ slider: EdgeSlider) -> some View {
        Image(systemName: slider.symbol)
            .font(Theme.Typeface.zoneIcon)
            .foregroundStyle(Theme.Palette.ink)
            .frame(width: Theme.Size.edgeBadge, height: Theme.Size.edgeBadge)
            .background(Theme.Palette.accent, in: RoundedRectangle(cornerRadius: Theme.Radius.zone))
            .overlay(alignment: .bottom) {
                if slider == .media {
                    Text(Strings.mediaTime(model.media))
                        .font(Theme.Typeface.note.monospacedDigit())
                        .foregroundStyle(Theme.Palette.ink)
                }
            }
            .accessibilityLabel(slider.title)
    }
}

extension PadSize {
    var scale: CGFloat {
        switch self {
        case .small: 0.75
        case .medium: 1
        case .large: 1.25
        }
    }
}

extension View {
    /// The dark, floating background of the pad, with room for its shadow.
    func padFrame(scale: CGFloat) -> some View {
        background(Theme.Palette.pad)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.pad))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.pad).strokeBorder(Theme.Palette.edge))
            .compositingGroup()
            .shadow(color: .black.opacity(0.4), radius: Theme.Space.large, y: Theme.Space.small)
            .scaled(scale)
            .padding(Theme.Size.shadowRoom)
    }

    /// Scales the drawing and the space it takes.
    fileprivate func scaled(_ scale: CGFloat) -> some View {
        ScaledLayout(scale: scale) { scaleEffect(scale, anchor: .topLeading) }
    }
}

private struct ScaledLayout: Layout {
    let scale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: .unspecified)
    }
}
