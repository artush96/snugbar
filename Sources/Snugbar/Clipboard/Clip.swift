import Foundation
import SnugbarCore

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
    let type: ClipType
    let title: String
    /// Given by the user to a pinned copy.
    let name: String
    let isPinned: Bool
    /// Higher for a copy that was made or used later.
    let recency: Int
    /// Bytes Snugbar stores for a picture without a file. 0 for everything else.
    let size: Int
    /// The stored picture, or the first file where it is on the Mac.
    let source: URL?
    /// Snugbar found words in the picture.
    let hasWords: Bool
    /// The words around what was searched for, when it was found in the picture.
    let excerpt: String
    /// The app it was copied in.
    let origin: ClipSource
    /// When it was last copied.
    let madeAt: Date
    /// False for copies from before Snugbar kept that time: then it may also be when they were last pasted.
    let isTimeExact: Bool

    var label: String { name.isEmpty ? title : name }
    var canOpen: Bool { kind != .text || type == .link || type == .email }
}

/// What to put back on the clipboard.
enum SavedClip: Sendable, Equatable {
    case text([String: Data])
    case image(Data)
    case files([URL])
    /// A file was moved or deleted.
    case gone

    static let plainType = "public.utf8-plain-text"

    /// Without formatting. Pictures and files stay as they are.
    var plain: SavedClip {
        guard case .text(let parts) = self, let text = parts[Self.plainType] else { return self }
        return .text([Self.plainType: text])
    }

    /// Joins neighbours of the same kind, so that fewer pastes are needed: text line by line, and files as one group.
    static func joined(_ clips: [SavedClip]) -> [SavedClip] {
        clips.reduce(into: []) { joined, clip in
            switch (joined.last, clip) {
            case (.text(let first), .text(let second)):
                guard let start = first[plainType], let end = second[plainType] else { break }
                joined[joined.count - 1] = .text([plainType: start + Data("\n".utf8) + end])
                return
            case (.files(let first), .files(let second)):
                joined[joined.count - 1] = .files(first + second)
                return
            default: break
            }
            joined.append(clip)
        }
    }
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
