import AppKit
import Observation
import SnugbarCore

/// Remembers which apps used the microphone or the camera. The list stays on this Mac, in a file of its own.
@MainActor
@Observable
final class DeviceWatch: Tool {
    private(set) var log = UseLog()

    /// Without a touch of the Mac for this long, nobody is there.
    private nonisolated static let awayAfter: TimeInterval = 5 * 60

    @ObservationIgnored private let settings: ConfigStore
    @ObservationIgnored private let finder: any DeviceUserFinding
    @ObservationIgnored private let file: URL
    @ObservationIgnored private let isOwnCamera: () -> Bool
    @ObservationIgnored private let isAway: () -> Bool
    @ObservationIgnored private let say: ((String) -> Void)?
    @ObservationIgnored private let message = MessagePanel()
    @ObservationIgnored private let window = ToolWindow()
    @ObservationIgnored var isSuspended = false

    nonisolated static var defaultFile: URL {
        ConfigStore.defaultFile.deletingLastPathComponent().appending(path: "Watch/uses.json")
    }

    /// - Parameters:
    ///   - isOwnCamera: true while our mirror is what uses the camera.
    ///   - say: shows the message. Tests replace it.
    init(
        settings: ConfigStore, finder: any DeviceUserFinding = DeviceUsers(),
        file: URL = DeviceWatch.defaultFile, isOwnCamera: @escaping () -> Bool = { false },
        isAway: @escaping () -> Bool = DeviceWatch.isNobodyThere, say: ((String) -> Void)? = nil
    ) {
        self.settings = settings
        self.finder = finder
        self.file = file
        self.isOwnCamera = isOwnCamera
        self.isAway = isAway
        self.say = say
        if let data = try? Data(contentsOf: file),
            let saved = try? JSONDecoder().decode(UseLog.self, from: data)
        {
            log = saved
        }
        finder.listen { [weak self] in self?.look() }
    }

    private var options: WatchSettings { settings.settings.watch }

    var current: [DeviceUse] { log.uses.filter { log.running.contains($0.id) } }

    func run(_ action: ToolAction) throws(ActionFailure) {}

    func settingsChanged() { look() }

    func openHistory() {
        guard !window.isOpen else { return window.bringUp() }
        window.show(
            Strings.watchHistory, size: Theme.Size.toolWindow, content: WatchHistoryView(watch: self))
    }

    func stop() {
        finder.stop()
        window.close()
        message.close()
        update([])
    }

    /// The switch went off, so nothing of this may stay behind.
    func forget() {
        do {
            try FileManager.default.removeItem(at: file)
        } catch CocoaError.fileNoSuchFile {
        } catch {
            Log.config.error(
                "The list of uses was not deleted: \(error.localizedDescription, privacy: .private)")
        }
    }

    func clear() {
        log.clear()
        save()
    }

    private func look() {
        var users: Set<DeviceUser> = []
        if options.watchesMic { users.formUnion(finder.users(of: .mic)) }
        if options.watchesCamera, !isOwnCamera() {
            let found = finder.users(of: .camera)
            // Another app in front doesn't make it another use.
            let going = current.filter { $0.user.device == .camera }.map(\.user)
            users.formUnion(found.isEmpty || going.isEmpty ? found : Set(going))
        }
        update(users)
    }

    private func update(_ users: Set<DeviceUser>) {
        var next = log
        let begun = next.update(users, at: .now, isAway: isAway())
        next.trim(days: options.maxAge, now: .now)
        guard next != log else { return }
        log = next
        save()
        for (use, isNew) in begun
        where options.tell == .always || options.tell == .newApps && isNew {
            let text = Strings.uses(use.user)
            if let say {
                say(text)
            } else {
                message.show(text, symbol: use.user.device.symbol, seconds: 4)
            }
        }
    }

    private func save() {
        let manager = FileManager.default
        let folder = file.deletingLastPathComponent()
        do {
            try manager.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(log).write(to: file, options: .atomic)
            try manager.setAttributes(
                [.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
        } catch {
            Log.config.error(
                "The list of uses was not saved: \(error.localizedDescription, privacy: .private)")
        }
    }

    nonisolated static func isNobodyThere() -> Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        if session?["CGSSessionScreenIsLocked"] as? Bool == true { return true }
        guard let any = CGEventType(rawValue: ~0) else { return false }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any) > awayAfter
    }
}

extension WatchedDevice {
    var symbol: String {
        switch self {
        case .mic: "mic"
        case .camera: "video"
        }
    }
}
