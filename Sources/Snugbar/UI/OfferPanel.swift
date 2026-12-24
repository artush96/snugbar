import AppKit
import SwiftUI

/// A question at the upper right that can be ignored. Never takes the focus.
@MainActor
final class OfferPanel {
    private static let staysFor: TimeInterval = 60

    private var panel: NSPanel?
    private var closing: Timer?

    func show(_ title: String, note: String, symbol: String, button: String, _ action: @escaping () -> Void) {
        close()
        guard let screen = NSScreen.main else { return }
        let view = NSHostingView(
            rootView: OfferView(
                title: title, note: note, symbol: symbol, button: button,
                accept: { [weak self] in
                    self?.close()
                    action()
                }, dismiss: { [weak self] in self?.close() }))
        view.frame.size = view.fittingSize
        let area = screen.visibleFrame
        let room = Theme.Size.shadowRoom - Theme.Space.medium
        let origin = NSPoint(
            x: area.maxX - view.frame.width + room, y: area.maxY - view.frame.height + room)
        let panel = NSPanel(
            contentRect: NSRect(origin: origin, size: view.frame.size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = view
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.orderFrontRegardless()
        self.panel = panel
        NSAccessibility.post(
            element: NSApplication.shared, notification: .announcementRequested,
            userInfo: [.announcement: "\(title). \(note)"])
        let timer = Timer(timeInterval: Self.staysFor, repeats: false) { [weak self] _ in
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

struct OfferView: View {
    let title: String
    let note: String
    let symbol: String
    let button: String
    let accept: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            HStack(alignment: .top, spacing: Theme.Space.medium) {
                Image(systemName: symbol).font(Theme.Typeface.zoneIcon).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Theme.Typeface.label)
                    Text(note).font(Theme.Typeface.note).foregroundStyle(Theme.Palette.glassMuted)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Theme.Space.small) {
                FilledButton(title: Strings.notNow, kind: .plain, fillsWidth: true, action: dismiss)
                FilledButton(title: button, kind: .primary, fillsWidth: true, action: accept)
            }
        }
        .padding(Theme.Space.large)
        .frame(width: Theme.Size.offer, alignment: .leading)
        .modifier(Glass(shape: RoundedRectangle(cornerRadius: Theme.Radius.preview)))
        .padding(Theme.Size.shadowRoom)
    }
}
