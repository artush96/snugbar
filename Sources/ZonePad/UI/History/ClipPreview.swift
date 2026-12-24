import SwiftUI
import ZonePadCore

/// A whole copy on glass: where it came from and when, and everything in it. Longer ones scroll.
struct ClipPreview: View {
    let clip: Clip
    let details: ClipDetails
    /// The picture of an image or video, when it could be read.
    let picture: CGImage?
    let size: CGSize

    private static let shape = RoundedRectangle(cornerRadius: Theme.Radius.preview)

    var body: some View {
        VStack(spacing: 0) {
            header
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: size.width, height: size.height)
        .foregroundStyle(Theme.Palette.onWindow)
        .background(Theme.Palette.previewVeil)
        .clipShape(Self.shape)
        .modifier(Glass(shape: Self.shape, hasShadow: false))
        .overlay(Self.shape.strokeBorder(.white.opacity(0.25)))
        .background { shadow }
        .padding(Theme.Size.previewRoom)
        .accessibilityHidden(true)
    }

    /// Only around the glass: under it, it would make the glass dark.
    private var shadow: some View {
        Self.shape
            .fill(.black)
            .shadow(color: .black.opacity(0.3), radius: 7, y: 3)
            .mask {
                Rectangle()
                    .padding(-Theme.Size.previewRoom)
                    .overlay(Self.shape.blendMode(.destinationOut))
                    .compositingGroup()
            }
    }

    // MARK: Where and when

    private var header: some View {
        HStack(spacing: Theme.Space.medium) {
            icon
            VStack(alignment: .leading, spacing: 1) {
                if clip.origin.name.isEmpty {
                    Text(time).font(Theme.Typeface.rowChosen)
                } else {
                    Text(clip.origin.name).font(Theme.Typeface.rowChosen)
                    Text(time).font(Theme.Typeface.caption).foregroundStyle(Theme.Palette.onWindowMuted)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let measure {
                Text(measure)
                    .font(Theme.Typeface.caption.monospacedDigit())
                    .lineLimit(1)
                    .padding(.horizontal, Theme.Space.small + 2)
                    .frame(height: Theme.Size.previewChip)
                    .background(Theme.Palette.glassHover, in: Capsule())
                    .layoutPriority(1)
            }
        }
        .padding(.horizontal, Theme.Size.previewInset.width)
        .frame(height: Theme.Size.previewHeader)
    }

    @ViewBuilder private var icon: some View {
        if clip.origin.id.isEmpty {
            Image(systemName: symbol)
                .font(Theme.Typeface.smallIcon)
                .frame(width: Theme.Size.rowIcon, height: Theme.Size.rowIcon)
                .background(Theme.Palette.glassHover, in: Circle())
        } else {
            AppIcon(bundleID: clip.origin.id, size: Theme.Size.rowIcon)
        }
    }

    private var symbol: String {
        if clip.origin == .screenshot { return "camera.viewfinder" }
        return switch clip.type {
        case .image: "photo"
        case .video: "film"
        case .link: "link"
        case .email: "envelope"
        case .color: "paintpalette"
        case .file: "doc"
        case .text: "text.alignleft"
        }
    }

    private var time: String { Strings.previewTime(clip.madeAt, isExact: clip.isTimeExact) }

    private var measure: String? {
        switch details {
        case .text(_, let count): color == nil ? Strings.previewLength(count) : nil
        case .picture: clip.size > 0 ? clip.size.formatted(.byteCount(style: .file)) : nil
        case .files(let files): files.count > 1 ? Strings.previewFiles(files.count) : nil
        }
    }

    // MARK: What

    @ViewBuilder private var content: some View {
        if let color {
            VStack(spacing: Theme.Space.medium) {
                RoundedRectangle(cornerRadius: Theme.Radius.control)
                    .fill(Color(red: color.red, green: color.green, blue: color.blue, opacity: color.alpha))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Radius.control)
                            .strokeBorder(.primary.opacity(0.15)))
                Text(clip.title).font(Theme.Typeface.label.monospaced()).lineLimit(1)
            }
            .padding(.horizontal, Theme.Size.previewInset.width)
            .padding(.bottom, Theme.Size.previewInset.height)
        } else if let picture {
            Image(decorative: picture, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control))
                .padding(.horizontal, Theme.Space.small)
                .padding(.bottom, Theme.Space.small)
        } else {
            // Lines fade out at the edges, as a sign that there is more.
            ScrollingText(
                text: Self.text(of: details) ?? clip.title,
                size: CGSize(width: size.width, height: size.height - Theme.Size.previewHeader)
            )
            .mask {
                VStack(spacing: 0) {
                    fade(from: .top)
                    Color.black
                    fade(from: .bottom)
                }
            }
        }
    }

    private var color: ClipColor? { Self.color(of: clip) }

    static func color(of clip: Clip) -> ClipColor? {
        clip.type == .color ? ClipRules.color(in: clip.title) : nil
    }

    private func fade(from edge: UnitPoint) -> some View {
        LinearGradient(
            colors: [.clear, .black], startPoint: edge, endPoint: edge == .top ? .bottom : .top
        )
        .frame(height: Theme.Size.previewInset.height)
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

/// AppKit's text view lays out only what is visible, so even millions of letters open at once. Never scale it, not even
/// for an animation: that moves the text away from its top.
private struct ScrollingText: NSViewRepresentable {
    let text: String
    /// Known before the text is set, so it is laid out only once.
    let size: CGSize

    func makeNSView(context: Context) -> NSScrollView {
        let view = NSTextView(usingTextLayoutManager: true)
        view.frame.size = size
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
        let scroll = NSScrollView(frame: CGRect(origin: .zero, size: size))
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        // A thin bar that floats over the text, also for people who always show scroll bars.
        scroll.scrollerStyle = .overlay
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
