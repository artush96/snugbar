import AppKit
import SnugbarCore

/// Where a copy came from.
struct ClipSource: Sendable, Equatable {
    /// The app's bundle ID. Empty when there is no app to show an icon of.
    var id = ""
    /// Saved too, so it can still be shown after the app was deleted.
    var name = ""

    static let unknown = ClipSource()
    static let screenshot = ClipSource(name: Strings.previewScreenshot)
    static let otherDevice = ClipSource(name: Strings.previewOtherDevice)

    /// The app in front, which is where people copy. macOS doesn't tell who really wrote to the clipboard.
    @MainActor static func inFront(_ app: NSRunningApplication?) -> ClipSource {
        guard let app else { return .unknown }
        return ClipSource(id: app.bundleIdentifier ?? "", name: app.localizedName ?? "")
    }
}

/// Everything a copy holds, for reading. Nothing here is put on the clipboard.
enum ClipDetails: Sendable, Equatable {
    /// `shown` has line breaks in very long lines. `count` is the length of the text as it was copied.
    case text(shown: String, count: Int)
    /// A picture Snugbar stored.
    case picture(URL)
    case files([URL])
}
