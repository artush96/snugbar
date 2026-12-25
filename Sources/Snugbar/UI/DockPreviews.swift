import AppKit
import SnugbarCore
import SwiftUI

/// The windows of an app, above its icon.
struct DockPreviews: View {
    static let card = CGSize(
        width: AppWindows.pictureSize.width + 16, height: AppWindows.pictureSize.height + 44)

    let dock: Dock
    let windows: [AppWindow]
    /// Along the edge of the screen.
    let room: CGFloat
    var isUpright = false
    let choose: (AppWindow) -> Void
    let end: (AppWindow) -> Void

    private var length: CGFloat {
        let one = isUpright ? Self.card.height : Self.card.width
        return CGFloat(windows.count) * (one + Theme.Space.small) - Theme.Space.small
    }

    var body: some View {
        VStack(spacing: Theme.Space.small) {
            // Without a scroll view when everything fits, so it never takes a swipe for nothing.
            if length <= room {
                cards
            } else {
                ScrollView(isUpright ? .vertical : .horizontal) { cards }
                    .frame(
                        width: isUpright ? Self.card.width : room,
                        height: isUpright ? room : Self.card.height)
            }
            if !dock.canTakePictures {
                Button(Strings.dockAllowPictures) { dock.openSettings() }
                    .buttonStyle(.plain).font(Theme.Typeface.caption)
                    .foregroundStyle(Theme.Palette.onWindowMuted)
            }
        }
        .padding(Theme.Space.small)
        .modifier(DockCardGlass())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Strings.dockPreviews)
    }

    private var cards: some View {
        let stack =
            isUpright
            ? AnyLayout(VStackLayout(spacing: Theme.Space.small))
            : AnyLayout(HStackLayout(spacing: Theme.Space.small))
        return stack {
            ForEach(windows) { window in
                PreviewCard(
                    window: window, picture: dock.windowPictures[window.id], choose: { choose(window) },
                    end: { end(window) })
            }
        }
    }
}

private struct PreviewCard: View {
    let window: AppWindow
    let picture: NSImage?
    let choose: () -> Void
    let end: () -> Void
    @State private var isHovered = false

    private var name: String { window.title.isEmpty ? DockPictures.name(ofApp: window.app) : window.title }

    var body: some View {
        VStack(spacing: Theme.Space.small) {
            ZStack {
                if let picture {
                    Image(nsImage: picture).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .shadow(color: .black.opacity(0.3), radius: 2)
                        .opacity(window.isMinimized ? 0.6 : 1)
                } else {
                    RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(0.08))
                    Image(nsImage: DockPictures.icon(at: window.app)).resizable().scaledToFit()
                        .frame(width: 56, height: 56)
                }
            }
            .frame(width: AppWindows.pictureSize.width, height: AppWindows.pictureSize.height)
            HStack(spacing: 4) {
                if window.isMinimized {
                    Image(systemName: "arrow.down.right.and.arrow.up.left").imageScale(.small)
                        .foregroundStyle(Theme.Palette.onWindowMuted)
                }
                Text(name).lineLimit(1).truncationMode(.middle)
            }
            .font(Theme.Typeface.row).frame(height: 18)
        }
        .padding(8)
        .frame(width: DockPreviews.card.width, height: DockPreviews.card.height)
        .background(
            .primary.opacity(isHovered ? 0.1 : 0), in: RoundedRectangle(cornerRadius: Theme.Radius.control)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: choose)
        .overlay(alignment: .topLeading) {
            Button(Strings.dockCloseWindow, systemImage: "xmark.circle.fill", action: end)
                .labelStyle(.iconOnly).buttonStyle(.plain).font(Theme.Typeface.smallIcon)
                .foregroundStyle(Theme.Palette.onPad, Theme.Palette.pad)
                .help(Strings.dockCloseWindow)
                .padding(4)
                .opacity(isHovered ? 1 : 0)
        }
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(window.isMinimized ? Strings.dockMinimised : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, choose)
        .accessibilityAction(named: Strings.dockCloseWindow, end)
    }
}

/// A minimised window in the Dock.
struct DockWindowPicture: View {
    let tile: DockTile
    let picture: NSImage?

    var body: some View {
        GeometryReader { area in
            let side = area.size.width
            let icon = Image(nsImage: DockPictures.icon(at: tile.path)).resizable().scaledToFit()
            ZStack {
                if let picture {
                    Image(nsImage: picture).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: side * 0.08))
                        .shadow(color: .black.opacity(0.35), radius: 1)
                        .frame(width: side, height: side)
                        .overlay(alignment: .bottomTrailing) { icon.frame(width: side * 0.45) }
                } else {
                    let shape = RoundedRectangle(cornerRadius: side * 0.14, style: .continuous)
                    shape.fill(.primary.opacity(0.1))
                        .overlay(shape.strokeBorder(.primary.opacity(0.25)))
                        .frame(width: side * 0.96, height: side * 0.76)
                    icon.frame(width: side * 0.56)
                }
            }
            .frame(width: side, height: area.size.height)
        }
    }
}
