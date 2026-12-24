import AppKit
import ZonePadCore

/// Notices new copies. macOS sends no message for them, so a counter is checked a few times a second.
@MainActor
final class ClipboardWatcher {
    /// With its tolerance and `settleTime` under 0.3 s, so quick copies are not missed.
    private static let interval = 0.2
    /// Apps write a copy in steps, and macOS counts them as one change. The mark for a secret may come last.
    private static let settleTime = 0.06
    private static let mostEmptyReads = 8
    /// Copied on an iPhone or another Mac, with Universal Clipboard.
    private static let remoteMark = NSPasteboard.PasteboardType("com.apple.is-remote-clipboard")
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
    private var leaving: (any NSObjectProtocol)?
    /// A change that was seen but not read yet, and the app it was made in.
    private var noticed: (change: Int, source: ClipSource, time: Date)?
    private var settling: Timer?
    /// How often the noticed change was still empty.
    private var emptyReads = 0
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
            MainActor.assumeIsolated { self?.notice() }
        }
        timer.tolerance = Self.interval / 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // Without this, something copied in a password app right before switching would count for the next app.
        leaving = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] message in
            let app = message.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let source = ClipSource(id: app?.bundleIdentifier ?? "", name: app?.localizedName ?? "")
            MainActor.assumeIsolated { self?.notice(leaving: source) }
        }
        updateAccess()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let leaving { NSWorkspace.shared.notificationCenter.removeObserver(leaving) }
        leaving = nil
        stopSettling()
        forgetNoticed()
        skipsNext = false
    }

    /// Ignores what is on the clipboard now, such as something ZonePad put there.
    func skipCurrent(at time: Date = .now) {
        stopSettling()
        forgetNoticed()
        seenChange = pasteboard.changeCount
        lastChange = time
    }

    /// Looks for a new copy. It is read a moment later, by `readNow`.
    /// - Parameter leaving: the app that just stopped being in front. A copy nobody noticed yet was made there.
    func notice(leaving: ClipSource? = nil) {
        let change = pasteboard.changeCount
        guard change != seenChange else { return forgetNoticed() }
        if change != noticed?.change {
            noticed = (change, leaving ?? .inFront(NSWorkspace.shared.frontmostApplication), .now)
            emptyReads = 0
            stopSettling()
        }
        guard settling == nil else { return }
        // A timer and not a task: it also runs while a menu is open.
        let timer = Timer(timeInterval: Self.settleTime, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.settled()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        settling = timer
    }

    private func settled() {
        stopSettling()
        // Something newer was copied meanwhile. It needs its own time.
        noticed?.change == pasteboard.changeCount ? readNow() : notice()
    }

    private func stopSettling() {
        settling?.invalidate()
        settling = nil
    }

    /// Returns after a copy made just now was read.
    func finishReading() async {
        guard timer != nil else { return }
        notice()
        // More than one turn only when something newer is copied, or when an app is slow to write.
        for _ in 0..<3 where hasUnread {
            try? await Task.sleep(for: .seconds(Self.settleTime))
            // Nothing to do when the timer was first.
            if settling?.fireDate.timeIntervalSinceNow ?? 1 <= 0 { settled() }
        }
    }

    /// Something was copied that wasn't read yet.
    var hasUnread: Bool { pasteboard.changeCount != seenChange }

    func readNow() {
        let change = pasteboard.changeCount
        guard change != seenChange else { return }
        let noticedTime = noticed?.time ?? .now
        let source =
            noticed?.change == change
            ? noticed?.source : .inFront(NSWorkspace.shared.frontmostApplication)
        // Emptied, but nothing written yet. A slow app gets some more time.
        if pasteboard.types?.isEmpty != false, emptyReads < Self.mostEmptyReads {
            emptyReads += 1
            return
        }
        let origin = source ?? .unknown
        forgetNoticed()
        seenChange = change
        lastChange = noticedTime
        updateAccess()
        if skipsNext {
            skipsNext = false
            return
        }
        let types = pasteboard.types ?? []
        let isRemote = types.contains(Self.remoteMark)
        guard hasAccess, let clip = read(from: isRemote ? nil : origin.id) else { return }
        // Another copy arrived while reading: this one may be half of each. Or it was marked as secret only now.
        guard pasteboard.changeCount == change, maySave(from: nil) else { return }
        onCopy?(clip, isRemote ? .otherDevice : origin)
    }

    private func forgetNoticed() {
        noticed = nil
        emptyReads = 0
    }

    private func maySave(from app: String?) -> Bool {
        ClipRules.maySave(
            types: (pasteboard.types ?? []).map(\.rawValue), fromApp: app, excluding: settings.excludedApps)
    }

    private func read(from app: String?) -> NewClip? {
        let types = pasteboard.types ?? []
        guard maySave(from: app) else { return nil }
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
