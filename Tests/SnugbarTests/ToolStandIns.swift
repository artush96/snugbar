import AppKit
import SnugbarCore

@testable import Snugbar

final class FakeMicrophones: MicrophoneControlling {
    var all: [Microphone] = [Microphone(id: "built-in", isDefault: true, isMuted: false, volume: nil)]
    var onChange: (@MainActor () -> Void)?
    var volumes: [String: Float?] = [:]

    func set(_ id: String, isMuted: Bool, volume: Float?) {
        volumes[id] = volume
        all = all.map {
            guard $0.id == id, $0.isMuted != nil else { return $0 }
            return Microphone(
                id: id, isDefault: $0.isDefault, isMuted: isMuted,
                volume: $0.volume == nil ? nil : isMuted ? 0 : volume ?? 0.5)
        }
    }
    func listen(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stop() { onChange = nil }
}

final class FakeUsers: DeviceUserFinding {
    var users: Set<DeviceUser> = []
    var onChange: (@MainActor () -> Void)?
    func users(of device: WatchedDevice) -> Set<DeviceUser> { users.filter { $0.device == device } }
    func listen(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stop() { onChange = nil }
}

final class FakeCamera: MirrorCamera {
    var access = CameraAccess.allowed
    var answer = CameraAccess.allowed
    var works = true
    var isOn = false
    var isMirrored = false
    var starts = 0
    let layer: CALayer = {
        let layer = CAGradientLayer()
        layer.colors = [NSColor.systemTeal.cgColor, NSColor.systemIndigo.cgColor]
        return layer
    }()
    var onChange: (() -> Void)?
    func ask() async { access = answer }
    func start(_ id: String?, isMirrored: Bool) async -> Bool {
        starts += 1
        isOn = works
        self.isMirrored = isMirrored
        return works
    }
    func stop() { isOn = false }
}

final class FakeMice: MouseFinding {
    var isConnected = true
    var onChange: (@MainActor () -> Void)?
    func listen(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stop() { onChange = nil }
}

final class FakeTap: MouseTapping {
    var isAllowed = true
    var decide: (@MainActor (MouseEvent) -> MouseDecision)?
    func start(_ decide: @escaping @MainActor (MouseEvent) -> MouseDecision) -> Bool {
        self.decide = isAllowed ? decide : nil
        return isAllowed
    }
    func stop() { decide = nil }
}

func temporaryDefaults() -> UserDefaults {
    // Never saved to disk by these tests for longer than they run.
    UserDefaults(suiteName: "snugbar-tests-\(UUID())") ?? UserDefaults()
}

extension ToolHost {
    /// Tools that touch no microphone, camera, mouse or file of the user.
    static func standIns(settings: ConfigStore) -> ToolHost {
        ToolHost(
            settings: settings,
            make: { id, settings in
                switch id {
                case .keepAwake: return KeepAwake(settings: settings)
                case .micMute:
                    return MicMute(
                        settings: settings, microphones: FakeMicrophones(), defaults: temporaryDefaults(),
                        say: { _ in })
                case .watch:
                    let finder = FakeUsers()
                    finder.users = [
                        DeviceUser(device: .mic, app: "us.zoom.xos", name: "Zoom", isCertain: true),
                        DeviceUser(device: .camera, app: "us.zoom.xos", name: "Zoom", isCertain: false),
                    ]
                    return DeviceWatch(
                        settings: settings, finder: finder,
                        file: FileManager.default.temporaryDirectory.appending(
                            path: "snugbar-watch-\(UUID())/uses.json"), isAway: { false }, say: { _ in })
                case .mirror: return Mirror(settings: settings, camera: FakeCamera(), showsWindow: false)
                case .mouse: return Mouse(settings: settings, devices: FakeMice(), tap: FakeTap())
                }
            })
    }
}
