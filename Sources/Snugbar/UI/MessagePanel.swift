import AppKit
import SwiftUI

/// A few words on the screen that go away by themselves. Takes no clicks and never the focus.
@MainActor
final class MessagePanel {
    private var panel: NSPanel?
    private var closing: Timer?

    func show(_ text: String, symbol: String, seconds: TimeInterval) {
        close()
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? .main else {
            return
        }
        let view = NSHostingView(rootView: MessageView(text: text, symbol: symbol))
        view.frame.size = view.fittingSize
        let area = screen.visibleFrame
        let origin = NSPoint(
            x: area.midX - view.frame.width / 2,
            y: area.minY + Theme.Size.padBottomMargin - Theme.Size.shadowRoom)
        let panel = NSPanel(
            contentRect: NSRect(origin: origin, size: view.frame.size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = view
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.orderFrontRegardless()
        self.panel = panel
        NSAccessibility.post(
            element: NSApplication.shared, notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        RunLoop.main.add(timer, forMode: .common)
        closing = timer
    }

    func close() {
        closing?.invalidate()
        closing = nil
        panel?.close()
        panel = nil
    }
}

struct MessageView: View {
    let text: String
    let symbol: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(Theme.Typeface.heading)
            .padding(.horizontal, Theme.Space.large)
            .padding(.vertical, Theme.Space.medium)
            .modifier(Glass(shape: Capsule()))
            .padding(Theme.Size.shadowRoom)
            .fixedSize()
    }
}
