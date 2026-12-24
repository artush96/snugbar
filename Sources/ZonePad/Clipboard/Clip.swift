import Foundation
import ZonePadCore

/// A copy as it was on the clipboard.
enum NewClip: Sendable, Equatable {
    /// The text and every format it came in, by pasteboard type. The plain text is one of them.
    case text(String, parts: [String: Data])
    case image(Data)
    case files([URL])
}

/// A row in the list.
struct Clip: Identifiable, Sendable, Equatable {
    enum Kind: String, Sendable { case text, image, files }

    let id: Int
    let kind: Kind
    let title: String
    /// Bytes ZonePad stores for a picture without a file. 0 for everything else.
    let size: Int
    /// The stored picture, or the first file where it is on the Mac.
    let source: URL?
}

/// What to put back on the clipboard.
enum SavedClip: Sendable, Equatable {
    case text([String: Data])
    case image(Data)
    case files([URL])
    /// A file was moved or deleted.
    case gone
}

/// How much to keep. 0 means unlimited everywhere, as in `ClipboardSettings`.
struct ClipLimits: Sendable, Equatable {
    var count: Int
    /// Bytes for pictures that have no file.
    var space = 2_000_000_000
    /// Seconds since a copy was made or last used.
    var age = 0
}

extension ClipLimits {
    init(_ settings: ClipboardSettings) {
        self.init(
            count: settings.limit, space: settings.space * 1_000_000_000, age: settings.maxAge * 86_400)
    }
}
