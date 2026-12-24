import Foundation
import ImageIO
import SnugbarCore
import Vision

/// Finds the words in saved pictures, so that search can use them. Works in the background, one picture at a time,
/// and only on this Mac.
@MainActor
final class WordReader {
    /// Lets other work go first when many pictures are waiting.
    private static let pause = Duration.milliseconds(200)
    /// About a 4K screen twice. Larger pictures are made smaller first, which keeps memory low.
    private nonisolated static let mostPixels = 16_000_000.0

    var onRead: (() -> Void)?

    private let store: ClipStore
    private var reading: Task<Void, Never>?
    private var isOn = false
    private var current: Clip.ID?
    /// Something was saved while the last picture was being read.
    private var hasMore = false

    init(store: ClipStore) {
        self.store = store
    }

    func start() {
        isOn = true
        wake()
    }

    /// What is found in the picture being read now is not kept.
    func stop() { isOn = false }

    /// Stops and lets the next start read the unfinished picture again. Doesn't wait: the first picture ever takes
    /// macOS about 40 s, because it prepares its model.
    func finish() async {
        stop()
        if let current { try? await store.setUnread(current) }
    }

    /// Call when a new picture may be waiting.
    func wake() {
        guard isOn, store.hasFile else { return }
        hasMore = true
        guard reading == nil else { return }
        reading = Task(priority: .utility) {
            while hasMore, isOn {
                hasMore = false
                await readAll()
            }
            reading = nil
            // Turned on again while the last picture was being finished.
            if isOn, hasMore { wake() }
        }
    }

    private func readAll() async {
        while isOn, let next = try? await store.takeUnread() {
            current = next.id
            defer { current = nil }
            let words = await Self.words(in: next.pictures)
            guard isOn else {
                try? await store.setUnread(next.id)
                return
            }
            try? await store.setWords(next.id, words)
            if !words.isEmpty { onRead?() }
            try? await Task.sleep(for: Self.pause)
        }
    }

    private nonisolated static func words(in pictures: [URL]) async -> String {
        pictures.map { picture in autoreleasepool { words(in: picture) } }
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private nonisolated static func words(in picture: URL) -> String {
        guard ClipFiles.opensQuickly(picture), let image = image(picture) else { return "" }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil else { return "" }
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }

    private nonisolated static func image(_ file: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
            let values = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = values[kCGImagePropertyPixelWidth] as? Double,
            let height = values[kCGImagePropertyPixelHeight] as? Double, width > 0, height > 0
        else { return nil }
        let scale = min(1, (mostPixels / (width * height)).squareRoot())
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height) * scale,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
