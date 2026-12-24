import AppKit
import SnugbarCore
import SwiftUI

/// The keys on the screen, and a ring where the mouse clicks. Takes no clicks, and does appear in recordings.
@MainActor
final class KeysPanel {
    private weak var tool: ShowKeys?
    private let panel: NSPanel
    private var ringPanel: NSPanel?
    private var hiding: Task<Void, Never>?

    init(tool: ShowKeys) {
        self.tool = tool
        panel = Self.makePanel()
        panel.contentView = NSHostingView(rootView: KeysView(tool: tool))
        panel.orderFrontRegardless()
    }

    /// Over the whole usable screen, so it can't get lost outside of it.
    func place() {
        guard let screen = NSScreen.screens.first else { return }
        panel.setFrame(screen.visibleFrame, display: true)
    }

    func ring() {
        let ring = ringPanel ?? Self.makePanel()
        ringPanel = ring
        let size = Theme.Size.clickRing
        let pointer = NSEvent.mouseLocation
        ring.setFrame(
            NSRect(x: pointer.x - size / 2, y: pointer.y - size / 2, width: size, height: size),
            display: false)
        if ring.contentView is NSHostingView<ClickRing> == false {
            ring.contentView = NSHostingView(rootView: ClickRing())
        }
        ring.orderFrontRegardless()
        hiding?.cancel()
        hiding = Task { [weak ring] in
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { ring?.orderOut(nil) }
        }
    }

    func close() {
        hiding?.cancel()
        ringPanel?.close()
        ringPanel = nil
        panel.close()
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }
}

struct ClickRing: View {
    var body: some View {
        Circle()
            .strokeBorder(Theme.Palette.accent, lineWidth: 4)
            .overlay(Circle().strokeBorder(Theme.Palette.ink.opacity(0.6), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

struct KeysView: View {
    let tool: ShowKeys

    private var settings: KeysSettings { tool.settings.settings.keys }

    var body: some View {
        HStack(spacing: Theme.Space.small) {
            if tool.isSecret {
                cap(Strings.keysSecret, symbol: "lock.fill")
            } else {
                ForEach(tool.stream.captions) { caption in
                    cap(caption.label, symbol: caption.kind == .zone ? "rectangle.grid.3x2.fill" : nil)
                }
            }
        }
        .padding(Theme.Space.extraLarge)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: settings.spot.alignment)
        // It shows only what the user's own keyboard already says.
        .accessibilityHidden(true)
    }

    private func cap(_ text: String, symbol: String?) -> some View {
        HStack(spacing: Theme.Space.small) {
            if let symbol { Image(systemName: symbol) }
            Text(text).lineLimit(1)
        }
        .font(.system(size: settings.size.points, weight: .semibold))
        .foregroundStyle(Theme.Palette.onPad)
        .padding(.horizontal, settings.size.points * 0.6)
        .padding(.vertical, settings.size.points * 0.35)
        .background(
            Theme.Palette.pad.opacity(0.92), in: RoundedRectangle(cornerRadius: settings.size.points * 0.45)
        )
        .overlay(
            RoundedRectangle(cornerRadius: settings.size.points * 0.45).strokeBorder(Theme.Palette.edge))
    }
}

extension KeysSettings.Size {
    var points: CGFloat {
        switch self {
        case .small: 18
        case .medium: 28
        case .large: 42
        }
    }
}

extension KeysSettings.Spot {
    var alignment: Alignment {
        switch self {
        case .topLeft: .topLeading
        case .top: .top
        case .topRight: .topTrailing
        case .bottomLeft: .bottomLeading
        case .bottom: .bottom
        case .bottomRight: .bottomTrailing
        }
    }
}
