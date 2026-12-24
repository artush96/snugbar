import SwiftUI
import ZonePadCore

/// A whole copy, where it came from and when. Longer ones scroll.
struct ClipPreview: View {
    let clip: Clip
    let details: ClipDetails
    /// The picture of an image or video, when it could be read.
    let picture: CGImage?
    let size: CGSize

    static let shape = RoundedRectangle(cornerRadius: Theme.Radius.panel)

    var body: some View {
        VStack(spacing: 0) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            origin
        }
        .frame(width: size.width, height: size.height)
        // Solid: it lies over the glass and text of the list.
        .background(Theme.Palette.window, in: Self.shape)
        .clipShape(Self.shape)
        .overlay(Self.shape.strokeBorder(.primary.opacity(0.15)))
        .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        switch details {
        case .text(let text, _): ScrollingText(text: text)
        case .picture, .files:
            if let picture {
                Image(decorative: picture, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(Theme.Space.medium)
            } else {
                ScrollingText(text: Self.text(of: details) ?? clip.title)
            }
        }
    }

    private var origin: some View {
        HStack(spacing: Theme.Space.small) {
            if !clip.origin.id.isEmpty {
                AppIcon(bundleID: clip.origin.id, size: Theme.Size.smallIcon)
            }
            if !clip.origin.name.isEmpty {
                Text(clip.origin.name).font(Theme.Typeface.rowChosen).lineLimit(1)
            }
            Text(Strings.previewTime(clip.madeAt, isExact: clip.isTimeExact))
                .foregroundStyle(Theme.Palette.onWindowMuted)
                .lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: 0)
            if case .text(_, let count) = details {
                Text(Strings.previewLength(count))
                    .foregroundStyle(Theme.Palette.onWindowMuted)
                    .lineLimit(1)
            }
        }
        .font(Theme.Typeface.row)
        .foregroundStyle(Theme.Palette.onWindow)
        .padding(.horizontal, Theme.Space.medium)
        .frame(height: Theme.Size.previewFooter)
    }

    /// Nil when there is only a picture.
    static func text(of details: ClipDetails) -> String? {
        switch details {
        case .text(let shown, _): shown
        case .picture: nil
        case .files(let files):
            files.map { ($0.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath }
                .joined(separator: "\n")
        }
    }
}

/// AppKit's text view lays out only what is visible, so even millions of letters open at once.
private struct ScrollingText: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let view = NSTextView(usingTextLayoutManager: true)
        view.isEditable = false
        view.isSelectable = false
        view.drawsBackground = false
        view.font = Theme.Typeface.previewText
        view.textColor = NSColor(Theme.Palette.onWindow)
        view.textContainerInset = Theme.Size.previewInset
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = true
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.autoresizingMask = .width
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView, view.string != text else { return }
        view.string = text
        view.scroll(.zero)
    }
}
