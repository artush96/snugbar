import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The history window. It takes the keyboard without making Snugbar the active app, so the app in front keeps
/// its cursor. It closes when anything else is clicked.
@MainActor
final class HistoryPanel: NSObject, NSWindowDelegate {
    private static let fade = 0.12

    private let model: HistoryModel
    private var closedAt = -Double.infinity
    var onClose: (() -> Void)?
    private lazy var window = makeWindow()
    private lazy var preview = PreviewPanel(model: model)

    init(model: HistoryModel) {
        self.model = model
        super.init()
        model.onPoint = { [weak self] clip, isInside in
            guard let self, window.isVisible else { return }
            isInside ? preview.point(at: clip) : preview.leave(clip)
        }
        model.onChange = { [weak self] in self?.preview.close() }
    }

    /// Builds the window without showing it. The first time takes macOS about 0.2 s.
    func prepare() { window.contentView?.layoutSubtreeIfNeeded() }

    var isVisible: Bool { window.isVisible }
    /// True within one click after the window closed.
    var hasJustClosed: Bool { ProcessInfo.processInfo.systemUptime - closedAt < 0.2 }

    /// - Parameter icon: the menu bar icon that was clicked. It only says which screen is meant: the window always opens at
    ///   the same place.
    func show(from icon: CGRect? = nil) {
        let pointer = icon.map { CGPoint(x: $0.midX, y: $0.midY) } ?? NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? .main else {
            return
        }
        // The window may open under a resting pointer, which isn't a wish to read that row.
        preview.close()
        window.setFrameOrigin(Self.origin(for: window.frame.size, area: screen.visibleFrame))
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
        preview.close()
        window.orderOut(nil)
        onClose?()
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    /// Centred, with the search field in the upper part of the screen.
    static func origin(for size: CGSize, area: CGRect) -> CGPoint {
        let top = area.maxY - area.height * Theme.Size.historyTop + Theme.Size.shadowRoom
        return CGPoint(
            x: area.midX - size.width / 2, y: max(top - size.height, area.minY - Theme.Size.shadowRoom))
    }

    private func makeWindow() -> NSWindow {
        let window = KeyWindow(
            contentRect: NSRect(origin: .zero, size: Theme.Size.historyWindow),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        window.model = model
        window.onInput = { [weak self] in self?.preview.close() }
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

    /// Handles the keys for the list. All others go to the search field.
    final class KeyWindow: NSPanel {
        var model: HistoryModel?
        /// A key, a click or scrolling in this window.
        var onInput: (() -> Void)?

        override var canBecomeKey: Bool { true }

        override func sendEvent(_ event: NSEvent) {
            switch event.type {
            case .keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel: onInput?()
            default: break
            }
            // A half-typed character, such as in Japanese, uses the same keys.
            let isComposing = (firstResponder as? NSTextView)?.hasMarkedText() ?? false
            if event.type == .keyDown, !isComposing, handle(event) { return }
            super.sendEvent(event)
        }

        private func handle(_ event: NSEvent) -> Bool {
            guard let model else { return false }
            let flags = event.modifierFlags
            let isShift = flags.contains(.shift)
            if model.naming != nil { return handleNaming(event, model) }
            if let picker = model.picker, picker.isShown { return handleTools(event, model, picker) }
            switch Int(event.keyCode) {
            case kVK_DownArrow where flags.contains(.option): model.movePin(by: 1)
            case kVK_UpArrow where flags.contains(.option): model.movePin(by: -1)
            case kVK_LeftArrow, kVK_RightArrow:
                let isRight = Int(event.keyCode) == kVK_RightArrow
                guard flags.isDisjoint(with: [.command, .shift, .option, .control]), isAtEdge(isRight) else {
                    return false
                }
                model.filter = model.filter.moved(by: isRight ? 1 : -1)
            case kVK_DownArrow: isShift ? model.extend(by: 1) : model.move(by: 1)
            case kVK_UpArrow: isShift ? model.extend(by: -1) : model.move(by: -1)
            case kVK_PageDown: model.move(by: 8)
            case kVK_PageUp: model.move(by: -8)
            case kVK_Tab: model.filter = model.filter.moved(by: isShift ? -1 : 1)
            case kVK_Return, kVK_ANSI_KeypadEnter:
                if !event.isARepeat {
                    model.use(
                        pastes: model.returnPastes != flags.contains(.command),
                        plain: model.pastesPlain != isShift)
                }
            case kVK_Escape: model.cancel()
            default:
                guard flags.intersection([.command, .shift, .option, .control]) == .command else {
                    return false
                }
                return handleCommand(event, model)
            }
            return true
        }

        /// While there is text to move through, the arrows move through it first.
        private func isAtEdge(_ isRight: Bool) -> Bool {
            guard let text = firstResponder as? NSTextView else { return true }
            let cursor = text.selectedRange()
            return cursor.length == 0 && cursor.location == (isRight ? text.string.utf16.count : 0)
        }

        private func handleNaming(_ event: NSEvent, _ model: HistoryModel) -> Bool {
            switch Int(event.keyCode) {
            case kVK_Return, kVK_ANSI_KeypadEnter: model.saveName()
            case kVK_Escape: model.cancel()
            case kVK_DownArrow, kVK_UpArrow, kVK_PageDown, kVK_PageUp, kVK_Tab: break
            default: return false
            }
            return true
        }

        private func handleTools(_ event: NSEvent, _ model: HistoryModel, _ picker: ToolPicker) -> Bool {
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let isGrid = picker.look == .apps
            switch Int(event.keyCode) {
            case kVK_DownArrow: picker.move(by: isGrid ? ToolPicker.columns : 1)
            case kVK_UpArrow: picker.move(by: isGrid ? -ToolPicker.columns : -1)
            case kVK_LeftArrow, kVK_RightArrow:
                let isRight = Int(event.keyCode) == kVK_RightArrow
                guard isGrid, flags.isEmpty, isAtEdge(isRight) else { return false }
                picker.move(by: isRight ? 1 : -1)
            case kVK_Tab: picker.look = isGrid ? .list : .apps
            case kVK_Return, kVK_ANSI_KeypadEnter:
                if !event.isARepeat, let tool = picker.selected { model.onCommand?(.openTool(tool)) }
            case kVK_Escape: model.cancel()
            default:
                guard flags == .command, KeyNames.name(of: event.keyCode) == "," else { return false }
                model.openSettings()
            }
            return true
        }

        private static let numbers = [
            kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8,
            kVK_ANSI_9,
        ]

        private func handleCommand(_ event: NSEvent, _ model: HistoryModel) -> Bool {
            if let row = Self.numbers.firstIndex(of: Int(event.keyCode)) {
                if !event.isARepeat { model.use(row: row + 1) }
                return true
            }
            if Int(event.keyCode) == kVK_Delete {
                if !event.isARepeat { model.delete() }
                return true
            }
            // The letter on the key, also while another script such as Armenian is chosen.
            switch KeyNames.name(of: event.keyCode) {
            case "K": HistoryMenu.show(for: model, in: self)
            case "O": model.open()
            case "R": model.reveal()
            case "T": model.copyWords()
            case "P": if !event.isARepeat { model.togglePin() }
            case "N": model.startNaming()
            case "Z":
                guard model.canUndo else { return false }
                model.undo()
            case ",": model.openSettings()
            default: return false
            }
            return true
        }
    }
}
