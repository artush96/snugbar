import AppKit
import SnugbarCore
import SwiftUI

/// Shows the whole copy beside the pointer once it rests on a row. The pointer can move into it to scroll.
@MainActor
final class PreviewPanel {
    struct Delays {
        var opening = Duration.milliseconds(450)
        /// From one row to the next while a preview is open.
        var changing = Duration.milliseconds(200)
        /// Time to get from the row into the preview.
        var closing = Duration.milliseconds(250)
    }

    /// How far the pointer must move before a row counts as pointed at.
    private static let movement: CGFloat = 3
    private static let measuredLength = 5000
    private static let fade = 0.12

    private let model: HistoryModel
    private let delays: Delays
    /// Tests have no pointer of their own.
    private let pointer: () -> CGPoint
    private let window: NSPanel
    private var pointed: Clip.ID?
    private(set) var shown: Clip.ID?
    private var isInside = false
    private var waiting: Task<Void, Never>?
    /// Where the pointer was when something else than the pointer changed the list.
    private var restingPlace: CGPoint?

    init(
        model: HistoryModel, delays: Delays = Delays(),
        pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation }
    ) {
        self.model = model
        self.delays = delays
        self.pointer = pointer
        window = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        // `ClipPreview` draws it around the glass.
        window.hasShadow = false
        // Above the history window, which stays the one with the keyboard.
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }

    var isVisible: Bool { window.isVisible }
    var contentView: NSView? { window.contentView }

    /// The pointer moved on this row.
    func point(at clip: Clip) {
        guard model.showsPreview else { return }
        let place = pointer()
        if let restingPlace {
            guard hypot(place.x - restingPlace.x, place.y - restingPlace.y) > Self.movement else { return }
            self.restingPlace = nil
        }
        guard pointed != clip.id else { return }
        pointed = clip.id
        // Back on the row it came from.
        if shown == clip.id { return stopWaiting() }
        wait(shown == nil ? delays.opening : delays.changing) { [weak self] in await self?.show(clip) }
    }

    /// The pointer left this row.
    func leave(_ clip: Clip) {
        guard pointed == clip.id else { return }
        pointed = nil
        closeSoon()
    }

    /// Closes at once. Nothing opens again until the pointer moves.
    func close() {
        stopWaiting()
        pointed = nil
        restingPlace = pointer()
        hide()
    }

    // MARK: Inside

    private func stopWaiting() {
        waiting?.cancel()
        waiting = nil
    }

    private func wait(_ time: Duration, then work: @escaping @MainActor () async -> Void) {
        waiting?.cancel()
        waiting = Task {
            try? await Task.sleep(for: time)
            guard !Task.isCancelled else { return }
            await work()
        }
    }

    private func closeSoon() {
        wait(delays.closing) { [weak self] in
            guard let self, !isInside, pointed == nil else { return }
            hide()
        }
    }

    private func hide() {
        shown = nil
        isInside = false
        window.orderOut(nil)
        window.alphaValue = 1
        // Gives back the memory of a long text or a large picture.
        window.contentView = nil
    }

    private func show(_ clip: Clip) async {
        guard let details = await model.details(of: clip) else {
            if !Task.isCancelled { hide() }
            return
        }
        let picture = await Self.picture(of: clip, details)
        // The pointer or the list may have moved on while the copy was read.
        guard !Task.isCancelled, pointed == clip.id else { return }
        let place = pointer()
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(place) }) ?? .main else {
            return
        }
        let size = Self.size(for: details, picture: picture, isColor: ClipPreview.color(of: clip) != nil)
        let frame = Self.frame(for: size, pointer: place, area: screen.visibleFrame)
        // From one row to the next it only changes. That is calmer than closing and opening.
        let isFirst = shown == nil
        let content = HoverView(
            rootView: ClipPreview(
                clip: clip, details: details, picture: picture, size: size))
        content.onHover = { [weak self] in self?.hover($0) }
        window.contentView = content
        let room = Theme.Size.previewRoom
        window.setFrame(frame.insetBy(dx: -room, dy: -room), display: true)
        window.alphaValue = isFirst ? 0 : 1
        window.orderFrontRegardless()
        shown = clip.id
        if isFirst { fadeIn() }
    }

    private func fadeIn() {
        NSAnimationContext.runAnimationGroup {
            $0.duration = Self.fade
            window.animator().alphaValue = 1
        }
    }

    private func hover(_ isInside: Bool) {
        self.isInside = isInside
        isInside ? stopWaiting() : closeSoon()
    }

    private static func picture(of clip: Clip, _ details: ClipDetails) async -> CGImage? {
        guard clip.type == .image || clip.type == .video else { return nil }
        switch details {
        case .text: return nil
        case .picture(let file): return await Thumbnails.large(file, isVideo: false)
        case .files(let files):
            // Several files are a list of places.
            guard files.count == 1, let file = files.first else { return nil }
            return await Thumbnails.large(file, isVideo: clip.type == .video)
        }
    }

    // MARK: Size and place

    /// As small as the copy allows.
    static func size(for details: ClipDetails, picture: CGImage?, isColor: Bool = false) -> CGSize {
        if isColor { return Theme.Size.previewColor }
        let largest = Theme.Size.previewLargest
        let smallest = Theme.Size.previewSmallest
        let header = Theme.Size.previewHeader
        if let picture {
            let margin = Theme.Space.small
            let room = CGSize(
                width: largest.width - 2 * margin, height: largest.height - header - margin)
            let (width, height) = (CGFloat(picture.width), CGFloat(picture.height))
            // Never larger than it is on a sharp screen.
            let scale = min(room.width / width, room.height / height, 0.5)
            return CGSize(
                width: max(width * scale + 2 * margin, smallest.width),
                height: max(height * scale + margin + header, smallest.height))
        }
        let text = ClipPreview.text(of: details) ?? ""
        let start = String(text.prefix(measuredLength))
        guard start.count < measuredLength else { return largest }
        let inset = Theme.Size.previewInset
        let bounds = NSAttributedString(string: start, attributes: [.font: Theme.Typeface.previewText])
            .boundingRect(
                with: CGSize(width: largest.width - 2 * inset.width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading])
        // The last part keeps rounding from adding a line or a scroll bar.
        return CGSize(
            width: min(max(bounds.width.rounded(.up) + 2 * inset.width + 2, smallest.width), largest.width),
            height: min(
                max(bounds.height.rounded(.up) + 2 * inset.height + header + 4, smallest.height),
                largest.height))
    }

    /// Below and to the right of the pointer, so moving straight down still reaches the next rows. On the other side
    /// where there is no room.
    static func frame(for size: CGSize, pointer: CGPoint, area: CGRect) -> CGRect {
        let gap = Theme.Size.previewGap
        var x = pointer.x + gap
        if x + size.width > area.maxX { x = pointer.x - gap - size.width }
        var y = pointer.y - gap - size.height
        if y < area.minY { y = pointer.y + gap }
        return CGRect(
            x: max(min(x, area.maxX - size.width), area.minX),
            y: max(min(y, area.maxY - size.height), area.minY), width: size.width, height: size.height)
    }

    /// Says when the pointer is inside, although this window never has the keyboard.
    private final class HoverView: NSHostingView<ClipPreview> {
        var onHover: ((Bool) -> Void)?
        private var area: NSTrackingArea?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let area { removeTrackingArea(area) }
            let room = Theme.Size.previewRoom
            let area = NSTrackingArea(
                rect: bounds.insetBy(dx: room, dy: room), options: [.mouseEnteredAndExited, .activeAlways],
                owner: self)
            addTrackingArea(area)
            self.area = area
        }

        override func mouseEntered(with event: NSEvent) {
            super.mouseEntered(with: event)
            if event.trackingArea === area { onHover?(true) }
        }

        override func mouseExited(with event: NSEvent) {
            super.mouseExited(with: event)
            if event.trackingArea === area { onHover?(false) }
        }
    }
}
