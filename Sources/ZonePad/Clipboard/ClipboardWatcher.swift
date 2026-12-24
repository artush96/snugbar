import AppKit
import ZonePadCore

/// Notices new copies. macOS sends no message for them, so a counter is checked a few times a second.
@MainActor
final class ClipboardWatcher {
    private static let interval = 0.25
    private static let savedTypes: [NSPasteboard.PasteboardType] = [.rtf, .html]

    var onCopy: ((NewClip) -> Void)?
    /// Called when macOS starts or stops letting ZonePad read the clipboard.
    var onAccessChanged: ((Bool) -> Void)?
    /// Leaves out the next copy, whatever it is.
    var skipsNext = false

    private let pasteboard: NSPasteboard
    private var timer: Timer?
    private var seenChange = 0
    private var hasAccess = true

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    /// Only copies made from now on count.
    func start() {
        guard timer == nil else { return }
        skipCurrent()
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
    func skipCurrent() { seenChange = pasteboard.changeCount }

    func check() {
        let change = pasteboard.changeCount
        guard change != seenChange else { return }
        seenChange = change
        updateAccess()
        if skipsNext {
            skipsNext = false
            return
        }
        guard hasAccess, let clip = read() else { return }
        // Another copy arrived while reading: this one may be half of each.
        guard pasteboard.changeCount == change else { return }
        onCopy?(clip)
    }

    private func read() -> NewClip? {
        let types = pasteboard.types ?? []
        let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        // Copied files also carry their name as text. They come with step 3 of docs/05.
        guard ClipRules.maySave(types: types.map(\.rawValue), fromApp: app), !types.contains(.fileURL),
            let text = pasteboard.string(forType: .string), text.contains(where: { !$0.isWhitespace }),
            text.utf8.count <= ClipRules.largestPart
        else { return nil }
        var parts = [NSPasteboard.PasteboardType.string.rawValue: Data(text.utf8)]
        for type in Self.savedTypes where types.contains(type) {
            guard let data = pasteboard.data(forType: type), data.count <= ClipRules.largestPart else {
                continue
            }
            parts[type.rawValue] = data
        }
        return NewClip(text: text, parts: parts)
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
