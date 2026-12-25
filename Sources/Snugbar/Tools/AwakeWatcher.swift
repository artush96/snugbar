import AppKit
import CoreGraphics
import SnugbarCore

/// What the rules of Keep awake need to know about this Mac. Nothing of it is stored or logged.
@MainActor
protocol AwakeWatching: AnyObject {
    func facts(for kinds: Set<AwakeRule.Kind>) -> AwakeFacts
    func ticks() -> ProcessorTicks?
    /// Nil when the file is gone.
    func mark(of file: URL) -> DownloadMark?
    var isLocked: Bool { get }
    /// Replaces what was listened to before.
    func listen(to kinds: Set<AwakeRule.Kind>, _ onChange: @escaping @MainActor () -> Void)
    func stop()
}

final class AwakeWatcher: AwakeWatching {
    /// A download can be a folder that looks like a file. More than this is not looked through.
    private static let mostFiles = 1000

    private var listeners: [(NotificationCenter, any NSObjectProtocol)] = []
    private var running: NSKeyValueObservation?

    func facts(for kinds: Set<AwakeRule.Kind>) -> AwakeFacts {
        var facts = AwakeFacts()
        if kinds.contains(.app) {
            facts.running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            facts.inFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        }
        if kinds.contains(.screen) { facts.hasOtherScreen = Self.hasOtherScreen }
        if kinds.contains(.drive) { facts.drives = Set(Self.drives().map(\.id)) }
        return facts
    }

    func ticks() -> ProcessorTicks? { StatsReader.ticks() }

    var isLocked: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool == true
    }

    func mark(of file: URL) -> DownloadMark? {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        // A new address: this one remembers what it read before.
        let file = URL(filePath: file.path(percentEncoded: false))
        guard let values = try? file.resourceValues(forKeys: keys) else { return nil }
        guard values.isDirectory == true else {
            return DownloadMark(size: Int64(values.fileSize ?? 0), changed: values.contentModificationDate)
        }
        var size: Int64 = 0
        var changed = values.contentModificationDate
        let inside = FileManager.default.enumerator(at: file, includingPropertiesForKeys: Array(keys))
        for _ in 0..<Self.mostFiles {
            guard let next = inside?.nextObject() as? URL else { break }
            guard let values = try? next.resourceValues(forKeys: keys) else { continue }
            size += Int64(values.fileSize ?? 0)
            changed = [changed, values.contentModificationDate].compactMap(\.self).max()
        }
        return DownloadMark(size: size, changed: changed)
    }

    private static var hasOtherScreen: Bool {
        var screens = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(screens.count), &screens, &count) == .success else {
            return false
        }
        return screens.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
    }

    /// Everything connected from outside, network folders too.
    static func drives() -> [AwakeDrive] {
        let keys: [URLResourceKey] = [
            .volumeIsInternalKey, .volumeIsRootFileSystemKey, .volumeUUIDStringKey, .volumeNameKey,
        ]
        let places =
            FileManager.default.mountedVolumeURLs(
                includingResourceValuesForKeys: keys, options: .skipHiddenVolumes) ?? []
        return places.compactMap { place in
            guard let values = try? place.resourceValues(forKeys: Set(keys)),
                values.volumeIsInternal != true, values.volumeIsRootFileSystem != true,
                let name = values.volumeName
            else { return nil }
            return AwakeDrive(id: values.volumeUUIDString ?? name, name: name)
        }
    }

    func listen(to kinds: Set<AwakeRule.Kind>, _ onChange: @escaping @MainActor () -> Void) {
        stop()
        let workspace = NSWorkspace.shared.notificationCenter
        var events: [(NotificationCenter, Notification.Name)] = []
        if kinds.contains(.app) {
            events.append((workspace, NSWorkspace.didActivateApplicationNotification))
            // The notices about start and end leave out apps without a Dock icon.
            running = NSWorkspace.shared.observe(\.runningApplications) { _, _ in
                Task { @MainActor in onChange() }
            }
        }
        if kinds.contains(.screen) {
            events.append((.default, NSApplication.didChangeScreenParametersNotification))
        }
        if kinds.contains(.drive) {
            events.append((workspace, NSWorkspace.didMountNotification))
            events.append((workspace, NSWorkspace.didUnmountNotification))
            events.append((workspace, NSWorkspace.didRenameVolumeNotification))
        }
        listeners = events.map { center, name in
            let listener = center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { onChange() }
            }
            return (center, listener)
        }
    }

    func stop() {
        for (center, listener) in listeners { center.removeObserver(listener) }
        listeners = []
        running?.invalidate()
        running = nil
    }
}
