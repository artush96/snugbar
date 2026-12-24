import Foundation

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

/// How much to keep.
struct ClipLimits: Sendable, Equatable {
    /// 0 means unlimited, as in `ClipboardSettings`.
    var count: Int
    /// Bytes for pictures that have no file.
    var space = 2_000_000_000
}
