import AppKit
import ZonePadCore

/// Notices new copies. macOS sends no message for them, so a counter is checked a few times a second.
@MainActor
final class ClipboardWatcher {
    private static let interval = 0.25
    private static let savedTypes: [NSPasteboard.PasteboardType] = [.rtf, .html]
    /// The best first. TIFF is what macOS offers when nothing else was copied.
    private static let pictureTypes = ["public.png", "public.jpeg", "public.heic", "public.tiff"].map {
        NSPasteboard.PasteboardType($0)
    }
    /// Before it is made smaller.
    private static let largestPicture = 500_000_000

    var onCopy: ((NewClip, ClipSource) -> Void)?
    /// Called when macOS starts or stops letting ZonePad read the clipboard.
    var onAccessChanged: ((Bool) -> Void)?
    /// Leaves out the next copy, whatever it is.
    var skipsNext = false
    /// What to save, and from which apps.
    var settings = ClipboardSettings()

    private let pasteboard: NSPasteboard
    private var timer: Timer?
    private var seenChange = 0
    /// When something was last put on the clipboard.
    private(set) var lastChange = Date.distantPast
    private var hasAccess = true

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    /// Only copies made from now on count.
    func start() {
        guard timer == nil else { return }
        skipCurrent(at: lastChange)
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = Self.interval / 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        updateAccess()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        skipsNext = false
    }

    /// Ignores what is on the clipboard now, such as something ZonePad put there.
    func skipCurrent(at time: Date = .now) {
        seenChange = pasteboard.changeCount
        lastChange = time
    }

    func check() {
        let change = pasteboard.changeCount
        guard change != seenChange else { return }
        seenChange = change
        lastChange = .now
        updateAccess()
        if skipsNext {
            skipsNext = false
            return
        }
        let app = NSWorkspace.shared.frontmostApplication
        guard hasAccess, let clip = read(from: app?.bundleIdentifier) else { return }
        // Another copy arrived while reading: this one may be half of each.
        guard pasteboard.changeCount == change else { return }
        onCopy?(clip, .inFront(app))
    }

    private func read(from app: String?) -> NewClip? {
        let types = pasteboard.types ?? []
        guard ClipRules.maySave(types: types.map(\.rawValue), fromApp: app, excluding: settings.excludedApps)
        else { return nil }
        // Copied files also carry their names as text and an icon as a picture, so they come first.
        if types.contains(.fileURL) { return settings.savesFiles ? files() : nil }
        let text = pasteboard.string(forType: .string) ?? ""
        let pictureType = Self.pictureTypes.first(where: types.contains)
        // A spreadsheet adds a picture of its cells to the text. A browser adds a picture's address to the picture.
        if let pictureType, ClipRules.isEmptyOrAddress(text) {
            guard settings.savesImages, let picture = pasteboard.data(forType: pictureType),
                picture.count <= Self.largestPicture
            else { return nil }
            return .image(picture)
        }
        return settings.savesText ? self.text(text, types: types) : nil
    }

    private func files() -> NewClip? {
        let found = pasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        let urls = (found as? [NSURL] ?? []).compactMap { $0.filePathURL }
        return urls.isEmpty || urls.count > ClipStore.mostFiles ? nil : .files(urls)
    }

    private func text(_ text: String, types: [NSPasteboard.PasteboardType]) -> NewClip? {
        guard text.contains(where: { !$0.isWhitespace }), text.utf8.count <= ClipRules.largestPart else {
            return nil
        }
        var parts = [NSPasteboard.PasteboardType.string.rawValue: Data(text.utf8)]
        for type in Self.savedTypes where types.contains(type) {
            guard let data = pasteboard.data(forType: type), data.count <= ClipRules.largestPart else {
                continue
            }
            parts[type.rawValue] = data
        }
        return .text(text, parts: parts)
    }

    /// Reading while macOS is set to ask would show its question at every copy.
    private func updateAccess() {
        var allowed = true
        if #available(macOS 15.4, *) {
            allowed = pasteboard.accessBehavior != .ask && pasteboard.accessBehavior != .alwaysDeny
        }
        guard allowed != hasAccess else { return }
        hasAccess = allowed
        onAccessChanged?(allowed)
    }
}
