import AppKit
import SwiftUI

/// Everything that can be done with the chosen copies, each with its key.
@MainActor
enum HistoryMenu {
    static func make(for model: HistoryModel) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let targets = model.targets
        guard let first = targets.first else { return menu }
        let isSingle = targets.count == 1

        let paste = Strings.historyPaste(targets.count)
        let copy = Strings.historyCopy(targets.count)
        let returnPastes = model.returnPastes
        if model.canPaste {
            menu.addItem(
                ActionItem(returnPastes ? paste : copy, key: "\r", modifiers: []) { model.use() })
            menu.addItem(
                ActionItem(returnPastes ? copy : paste, key: "\r") { model.use(pastes: !returnPastes) })
        } else {
            menu.addItem(ActionItem(copy, key: "\r", modifiers: []) { model.use(pastes: false) })
        }
        if targets.contains(where: { $0.kind == .text }) {
            menu.addItem(
                ActionItem(
                    model.pastesPlain ? Strings.historyWithFormatting : Strings.historyPlain, key: "\r",
                    modifiers: .shift
                ) { model.use(plain: !model.pastesPlain) })
        }
        if isSingle, first.canOpen || first.hasWords {
            menu.addItem(.separator())
            if first.canOpen { menu.addItem(ActionItem(openTitle(first), key: "o") { model.open() }) }
            if first.kind == .files {
                menu.addItem(ActionItem(Strings.historyShowInFinder, key: "r") { model.reveal() })
            }
            if first.hasWords {
                menu.addItem(ActionItem(Strings.historyCopyWords, key: "t") { model.copyWords() })
            }
        }
        menu.addItem(.separator())
        menu.addItem(
            ActionItem(targets.allSatisfy(\.isPinned) ? Strings.historyUnpin : Strings.historyPin, key: "p") {
                model.togglePin()
            })
        if isSingle, first.isPinned {
            menu.addItem(ActionItem(Strings.historyName, key: "n") { model.startNaming() })
            if model.pinCount > 1 {
                let (up, down) = (String(UnicodeScalar(0xF700)!), String(UnicodeScalar(0xF701)!))
                menu.addItem(
                    ActionItem(Strings.historyMoveUp, key: up, modifiers: .option) { model.movePin(by: -1) })
                menu.addItem(
                    ActionItem(Strings.historyMoveDown, key: down, modifiers: .option) {
                        model.movePin(by: 1)
                    })
            }
        }
        menu.addItem(ActionItem(Strings.historyDelete(targets.count), key: "\u{8}") { model.delete() })
        if model.canUndo {
            menu.addItem(ActionItem(Strings.historyUndoDelete, key: "z") { model.undo() })
        }
        return menu
    }

    private static func openTitle(_ clip: Clip) -> String {
        switch clip.type {
        case .link: Strings.historyOpenLink
        case .email: Strings.historyWriteEmail
        default: Strings.historyOpen
        }
    }

    /// Opens the menu beside the selected row.
    static func show(for model: HistoryModel, in window: NSWindow) {
        guard let view = window.contentView, !model.targets.isEmpty else { return }
        let row = anchors(in: view).first { $0.clip.id == model.selection }
        let place = row.map { $0.convert(NSPoint(x: $0.bounds.midX, y: $0.bounds.midY), to: nil) }
        make(for: model).popUp(
            positioning: nil,
            at: view.convert(place ?? NSPoint(x: view.bounds.midX, y: view.bounds.midY), from: nil),
            in: view)
    }

    private static func anchors(in view: NSView) -> [RowAnchor.Anchor] {
        view.subviews.flatMap { ($0 as? RowAnchor.Anchor).map { [$0] } ?? anchors(in: $0) }
    }
}

/// Lies over a row. It only takes two-finger clicks, and tells the menu where the row is.
struct RowAnchor: NSViewRepresentable {
    let clip: Clip
    let model: HistoryModel

    func makeNSView(context: Context) -> Anchor { Anchor(clip: clip, model: model) }
    func updateNSView(_ view: Anchor, context: Context) { view.clip = clip }

    final class Anchor: NSView {
        var clip: Clip
        private let model: HistoryModel

        init(clip: Clip, model: HistoryModel) {
            self.clip = clip
            self.model = model
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Not used") }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent, Self.opensMenu(event) else { return nil }
            return super.hitTest(point)
        }

        private static func opensMenu(_ event: NSEvent) -> Bool {
            switch event.type {
            case .rightMouseDown, .rightMouseUp: true
            case .leftMouseDown, .leftMouseUp: event.modifierFlags.contains(.control)
            default: false
            }
        }

        override func rightMouseDown(with event: NSEvent) { showMenu(event) }
        override func mouseDown(with event: NSEvent) { showMenu(event) }

        private func showMenu(_ event: NSEvent) {
            model.point(at: clip)
            NSMenu.popUpContextMenu(HistoryMenu.make(for: model), with: event, for: self)
        }
    }
}
