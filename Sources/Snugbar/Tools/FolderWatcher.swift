import CoreServices
import Foundation

/// Says that something changed directly or deeper in some folders. macOS wakes us, nothing is polled.
@MainActor
final class FolderWatcher {
    /// Changes in quick succession arrive as one, in seconds.
    private static let latency = 2.0

    private var stream: FSEventStreamRef?
    private var onChange: (() -> Void)?

    func start(_ folders: [URL], onChange: @escaping () -> Void) {
        stop()
        self.onChange = onChange
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        let paths = folders.map { $0.path(percentEncoded: false) } as CFArray
        let created = FSEventStreamCreate(
            nil,
            { _, info, _, _, _, _ in
                guard let info else { return }
                // The stream reports on the main queue and is closed before this object goes away.
                MainActor.assumeIsolated {
                    Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue().onChange?()
                }
            }, &context, paths, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), Self.latency, 0)
        guard let created else { return }
        FSEventStreamSetDispatchQueue(created, .main)
        FSEventStreamStart(created)
        stream = created
    }

    /// Must be called before letting go of this object, after `start`.
    func stop() {
        onChange = nil
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }
}
