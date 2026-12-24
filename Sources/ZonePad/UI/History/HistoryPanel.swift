import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The history window. It takes the keyboard without making ZonePad the active app, so the app in front keeps
/// its cursor. It closes when anything else is clicked.
@MainActor
final class HistoryPanel: NSObject, NSWindowDelegate {
    private static let fade = 0.12

    private let model: HistoryModel
    private var closedAt = -Double.infinity
    private lazy var window = makeWindow()

    init(model: HistoryModel) {
        self.model = model
    }

    var isVisible: Bool { window.isVisible }
    /// True within one click after the window closed.
    var hasJustClosed: Bool { ProcessInfo.processInfo.systemUptime - closedAt < 0.2 }

    /// - Parameter icon: opens under the menu bar icon. Nil opens in the middle of the screen in use.
    func show(below icon: CGRect? = nil) {
        let pointer = icon.map { CGPoint(x: $0.midX, y: $0.midY) } ?? NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? .main else {
            return
        }
        window.setFrameOrigin(Self.origin(for: window.frame.size, area: screen.visibleFrame, icon: icon))
        let isAnimated = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        window.alphaValue = isAnimated ? 0 : 1
        window.makeKeyAndOrderFront(nil)
        guard isAnimated else { return }
        NSAnimationContext.runAnimationGroup {
            $0.duration = Self.fade
            window.animator().alphaValue = 1
        }
    }

    func close() {
        guard window.isVisible else { return }
        closedAt = ProcessInfo.processInfo.systemUptime
        window.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    /// Under the icon, or centred with the search field in the upper part of the screen.
    static func origin(for size: CGSize, area: CGRect, icon: CGRect? = nil) -> CGPoint {
        let room = Theme.Size.shadowRoom
        if let icon {
            let right = area.maxX - Theme.Space.small - size.width + room
            let left = area.minX + Theme.Space.small - room
            return CGPoint(
                x: max(min(icon.midX - size.width / 2, right), left),
                y: min(icon.minY, area.maxY) - Theme.Space.small + room - size.height)
        }
        let top = area.maxY - area.height * Theme.Size.historyTop + Theme.Size.shadowRoom
        return CGPoint(
            x: area.midX - size.width / 2, y: max(top - size.height, area.minY - Theme.Size.shadowRoom))
    }

    private func makeWindow() -> NSWindow {
        let window = KeyWindow(
            contentRect: NSRect(origin: .zero, size: Theme.Size.historyWindow),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        window.model = model
        window.contentView = NSHostingView(rootView: HistoryView(model: model))
        window.setContentSize(Theme.Size.historyWindow)
        window.title = Strings.historyTitle
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .statusBar
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.delegate = self
        return window
    }

    /// Handles the keys that move through the list. All others go to the search field.
    final class KeyWindow: NSPanel {
        var model: HistoryModel?

        override var canBecomeKey: Bool { true }

        override func sendEvent(_ event: NSEvent) {
            // A half-typed character, such as in Japanese, uses the same keys.
            let isComposing = (firstResponder as? NSTextView)?.hasMarkedText() ?? false
            if event.type == .keyDown, !isComposing, handle(event) { return }
            super.sendEvent(event)
        }

        private func handle(_ event: NSEvent) -> Bool {
            guard let model else { return false }
            let isCommand = event.modifierFlags.contains(.command)
            switch Int(event.keyCode) {
            case kVK_DownArrow: model.move(by: 1)
            case kVK_UpArrow: model.move(by: -1)
            case kVK_PageDown: model.move(by: 8)
            case kVK_PageUp: model.move(by: -8)
            case kVK_Return, kVK_ANSI_KeypadEnter:
                if !event.isARepeat { model.use(pastes: model.returnPastes != isCommand) }
            case kVK_Escape: model.cancel()
            default: return false
            }
            return true
        }
    }
}
