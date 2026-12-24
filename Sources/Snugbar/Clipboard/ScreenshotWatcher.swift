import CoreServices
import Foundation

/// Notices files that macOS marked as a screenshot or screen recording, in the folder where it saves them.
@MainActor
final class ScreenshotWatcher {
    struct Shot: Sendable, Equatable {
        let file: URL
        let taken: Date
    }

    private static let latency = 0.1
    /// How often to look whether the user chose another folder. macOS sends no message for it.
    private static let folderCheck = 10.0
    private static let mark = "com.apple.metadata:kMDItemIsScreenCapture"

    var onShot: ((Shot) -> Void)?
    /// False when macOS doesn't let Snugbar see the folder.
    var onAccessChanged: ((Bool) -> Void)?

    private let chosenFolder: @MainActor () -> URL
    /// The folder being watched, as macOS spells it in its messages.
    private var folder: String?
    private var stream: FSEventStreamRef?
    private var timer: Timer?
    private var opening: Task<Void, Never>?
    private var started = Date.distantFuture
    /// One file causes several messages. A renamed file keeps its number.
    private var seen: Set<UInt64> = []

    init(folder: @escaping @MainActor () -> URL = ScreenshotWatcher.systemFolder) {
        chosenFolder = folder
    }

    func start() {
        guard timer == nil else { return }
        started = .now
        let timer = Timer(timeInterval: Self.folderCheck, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.followFolder() }
        }
        timer.tolerance = Self.folderCheck / 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        followFolder()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        opening?.cancel()
        opening = nil
        closeStream()
        folder = nil
    }

    /// Tries a folder again that macOS refused before.
    func retry() {
        guard timer != nil, stream == nil else { return }
        folder = nil
        followFolder()
    }

    private func followFolder() {
        let path = Self.realPath(chosenFolder())
        guard path != folder else { return }
        folder = path
        closeStream()
        opening?.cancel()
        opening = Task { [weak self] in
            // macOS may show its question now, and waits here for the answer.
            let isAllowed = await Self.canOpen(path)
            guard !Task.isCancelled, let self else { return }
            if isAllowed { self.openStream(path) }
            self.onAccessChanged?(isAllowed)
        }
    }

    private nonisolated static func canOpen(_ path: String) async -> Bool {
        guard let folder = opendir(path) else { return errno != EPERM && errno != EACCES }
        closedir(folder)
        return true
    }

    private func openStream(_ path: String) {
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        let flags = kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents
        let created = FSEventStreamCreate(
            nil,
            { _, info, _, paths, _, _ in
                guard let info else { return }
                let paths = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
                // The stream reports on the main queue and is closed before this object goes away.
                MainActor.assumeIsolated {
                    Unmanaged<ScreenshotWatcher>.fromOpaque(info).takeUnretainedValue().changed(paths)
                }
            }, &context, [path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), Self.latency,
            UInt32(flags))
        guard let created else { return }
        FSEventStreamSetDispatchQueue(created, .main)
        FSEventStreamStart(created)
        stream = created
    }

    private func closeStream() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    private func changed(_ paths: [String]) {
        for path in paths {
            let file = path as NSString
            // While it is being written, the file has a hidden name.
            guard file.deletingLastPathComponent == folder, !file.lastPathComponent.hasPrefix(".") else {
                continue
            }
            var info = stat()
            guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, !seen.contains(info.st_ino),
                getxattr(path, Self.mark, nil, 0, 0, 0) > 0
            else { continue }
            let time = info.st_birthtimespec
            let taken = Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1e9)
            // An old screenshot that was only moved or changed is not a new one.
            guard taken >= started else { continue }
            seen.insert(info.st_ino)
            onShot?(Shot(file: URL(filePath: path), taken: taken))
        }
    }

    /// Where macOS saves screenshots: the folder chosen in its Screenshot app, or the Desktop.
    static func systemFolder() -> URL {
        let app = "com.apple.screencapture" as CFString
        CFPreferencesAppSynchronize(app)
        if let path = CFPreferencesCopyAppValue("location" as CFString, app) as? String {
            let folder = URL(filePath: (path as NSString).expandingTildeInPath)
            if ClipFiles.exists(folder) { return folder }
        }
        return URL.desktopDirectory
    }

    private static func realPath(_ url: URL) -> String {
        let path = url.path(percentEncoded: false)
        guard let real = realpath(path, nil) else { return path }
        defer { free(real) }
        return String(cString: real)
    }
}
