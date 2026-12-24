import AppKit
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

    private func follow() {
        let isVisible = withObservationTracking {
            model.isPadVisible
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
        isVisible ? show() : panel.orderOut(nil)
    }

    private func show() {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? .main else {
            return
        }
        let size = panel.frame.size
        let area = screen.visibleFrame
        panel.setFrameOrigin(
            NSPoint(
                x: area.midX - size.width / 2,
                y: area.minY + Theme.Size.padBottomMargin - Theme.Size.shadowRoom))
        panel.orderFrontRegardless()
    }

    private func makePanel() -> NSPanel {
        let view = NSHostingView(rootView: OverlayContent(model: model))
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

    var body: some View {
        PadView(layout: model.layout, highlighted: model.highlighted)
            .frame(width: Theme.Size.pad.width, height: Theme.Size.pad.height)
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.pad).strokeBorder(Theme.Palette.edge))
            .compositingGroup()
            .shadow(color: .black.opacity(0.4), radius: Theme.Space.large, y: Theme.Space.small)
            .padding(Theme.Size.shadowRoom)
    }
}
