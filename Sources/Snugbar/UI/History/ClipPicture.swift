import AVFoundation
import AppKit
import SnugbarCore
import SwiftUI
import UniformTypeIdentifiers

/// The small picture at the start of a row: the image, a frame of the video, or an icon.
struct ClipPicture: View {
    let clip: Clip
    var size = Theme.Size.historyPicture
    @State private var picture: NSImage?

    var body: some View {
        content
            .frame(width: size.width, height: size.height)
            .accessibilityHidden(true)
            .task(id: clip.source) {
                picture = nil
                guard let file = clip.source, let kind else { return }
                picture = await Thumbnails.shared.picture(of: file, isVideo: kind == .video)
            }
    }

    private enum Kind { case image, video }

    /// Nil for files without a picture of their own.
    private var kind: Kind? {
        switch clip.type {
        case .image: .image
        case .video: .video
        default: nil
        }
    }

    private var type: UTType? { clip.source.flatMap { UTType(filenameExtension: $0.pathExtension) } }

    @ViewBuilder private var content: some View {
        if let picture {
            Image(nsImage: picture)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.historyPicture))
                .overlay {
                    if kind == .video {
                        Image(systemName: "play.fill")
                            .font(Theme.Typeface.note)
                            .foregroundStyle(.white)
                            .shadow(radius: 2)
                    }
                }
        } else {
            switch clip.kind {
            case .text: symbol
            case .image: Image(systemName: "photo").font(Theme.Typeface.smallIcon)
            case .files:
                // By name only: this never opens the file.
                Image(nsImage: NSWorkspace.shared.icon(for: type ?? .data)).resizable().scaledToFit()
            }
        }
    }
}

extension ClipPicture {
    @ViewBuilder fileprivate var symbol: some View {
        if clip.type == .color, let color = ClipRules.color(in: clip.title) {
            Circle()
                .fill(Color(red: color.red, green: color.green, blue: color.blue, opacity: color.alpha))
                .overlay(Circle().strokeBorder(.primary.opacity(0.3)))
                .frame(width: Theme.Size.smallIcon, height: Theme.Size.smallIcon)
        } else {
            Image(
                systemName: clip.type == .link ? "link" : clip.type == .email ? "envelope" : "text.alignleft"
            )
            .font(Theme.Typeface.smallIcon)
        }
    }
}

/// Small pictures of images and videos. They live in memory only: the system's own service would store them on disk.
@MainActor
final class Thumbnails {
    static let shared = Thumbnails()

    /// For sharp screens.
    nonisolated private static let pixels = 2 * Theme.Size.historyPicture.width * 1.5

    private let cache = NSCache<NSURL, NSImage>()

    init() { cache.countLimit = 200 }

    func picture(of file: URL, isVideo: Bool) async -> NSImage? {
        if let known = cache.object(forKey: file as NSURL) { return known }
        guard await Self.opensQuickly(file) else { return nil }
        let made = isVideo ? await Self.frame(of: file) : await Self.small(file)
        guard let made else { return nil }
        let picture = NSImage(cgImage: made, size: .zero)
        cache.setObject(picture, forKey: file as NSURL)
        return picture
    }

    /// Away from the main thread: a server that doesn't answer must not stop the list.
    private nonisolated static func opensQuickly(_ file: URL) async -> Bool { ClipFiles.opensQuickly(file) }

    /// For the preview. Not kept.
    nonisolated static func large(_ file: URL, isVideo: Bool) async -> CGImage? {
        guard ClipFiles.opensQuickly(file) else { return nil }
        let pixels = 2 * Theme.Size.previewLargest.width
        return isVideo ? await frame(of: file, pixels: pixels) : await small(file, pixels: pixels)
    }

    /// Reads the picture at the size it is shown, never whole.
    private nonisolated static func small(_ file: URL, pixels: CGFloat = pixels) async -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private nonisolated static func frame(of file: URL, pixels: CGFloat = pixels) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: pixels, height: pixels)
        return try? await generator.image(at: .zero).image
    }
}
