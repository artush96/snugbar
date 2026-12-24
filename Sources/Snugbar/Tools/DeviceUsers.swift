import AppKit
import CoreAudio
import CoreMediaIO
import SnugbarCore

@MainActor
protocol DeviceUserFinding: AnyObject {
    func users(of device: WatchedDevice) -> Set<DeviceUser>
    func listen(_ onChange: @escaping @MainActor () -> Void)
    func stop()
}

/// Asks macOS which programs use the microphone, and whether a camera is on. Never reads sound or pictures.
final class DeviceUsers: DeviceUserFinding {
    private static let programs = AudioObjects.address(kAudioHardwarePropertyProcessObjectList)
    private static let isListening = AudioObjects.address(kAudioProcessPropertyIsRunningInput)
    private static let devices = AudioObjects.address(kAudioHardwarePropertyDevices)
    private static let isRunning = AudioObjects.address(kAudioDevicePropertyDeviceIsRunningSomewhere)

    private var audio: AudioListener?
    private var cameras: CameraListener?
    private var followed: [AudioObjectID] = []

    func users(of device: WatchedDevice) -> Set<DeviceUser> {
        switch device {
        case .mic: micUsers
        case .camera:
            // macOS doesn't tell which app it is.
            Cameras.isAnyOn ? [Self.frontApp] : []
        }
    }

    private var micUsers: Set<DeviceUser> {
        guard #available(macOS 14.2, *) else {
            let isOn = audioObjects.contains { AudioObjects.number($0, Self.isRunning, as: UInt32.self) == 1 }
            return isOn ? [DeviceUser(device: .mic, app: nil, name: nil, isCertain: false)] : []
        }
        let own = getpid()
        return Set(
            audioObjects.compactMap { program in
                guard AudioObjects.number(program, Self.isListening, as: UInt32.self) == 1,
                    let process = AudioObjects.number(
                        program, AudioObjects.address(kAudioProcessPropertyPID), as: pid_t.self),
                    process != own
                else { return nil }
                return Self.user(
                    process: process, bundleID: AudioObjects.text(program, kAudioProcessPropertyBundleID))
            })
    }

    /// Browsers and others listen through a helper inside their app, so this looks for the outermost app.
    private static func user(process: pid_t, bundleID: String?) -> DeviceUser {
        let running = NSRunningApplication(processIdentifier: process)
        let path = running?.bundleURL?.path(percentEncoded: false) ?? programPath(process)
        if let app = path.flatMap(outermostApp), let bundle = Bundle(url: app),
            let id = bundle.bundleIdentifier
        {
            let name = FileManager.default.displayName(atPath: app.path(percentEncoded: false))
            return DeviceUser(device: .mic, app: id, name: name, isCertain: true)
        }
        let name = running?.localizedName ?? path.map { URL(filePath: $0).lastPathComponent } ?? bundleID
        return DeviceUser(device: .mic, app: bundleID ?? name, name: name, isCertain: true)
    }

    static func outermostApp(of path: String) -> URL? {
        let parts = path.split(separator: "/")
        guard let index = parts.firstIndex(where: { $0.hasSuffix(".app") }) else { return nil }
        return URL(filePath: "/" + parts[...index].joined(separator: "/"))
    }

    private static func programPath(_ process: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(process, &buffer, UInt32(buffer.count))
        return length > 0 ? String(bytes: buffer.prefix(Int(length)), encoding: .utf8) : nil
    }

    private static var frontApp: DeviceUser {
        let app = NSWorkspace.shared.frontmostApplication
        return DeviceUser(
            device: .camera, app: app?.bundleIdentifier, name: app?.localizedName, isCertain: false)
    }

    func listen(_ onChange: @escaping @MainActor () -> Void) {
        stop()
        audio = AudioListener { [weak self] in
            self?.follow()
            onChange()
        }
        cameras = CameraListener(onChange)
        follow()
    }

    func stop() {
        audio?.stop()
        audio = nil
        cameras?.stop()
        cameras = nil
        followed = []
    }

    /// The programs that use sound, or on older versions of macOS the devices.
    private var audioObjects: [AudioObjectID] {
        if #available(macOS 14.2, *) { return AudioObjects.objects(AudioObjects.system, Self.programs) }
        return AudioObjects.objects(AudioObjects.system, Self.devices).filter {
            AudioObjects.size(
                $0, AudioObjects.address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput)) > 0
        }
    }

    private func follow() {
        let objects = audioObjects
        guard objects != followed || objects.isEmpty else { return }
        followed = objects
        if #available(macOS 14.2, *) {
            audio?.follow([(AudioObjects.system, Self.programs)] + objects.map { ($0, Self.isListening) })
        } else {
            audio?.follow([(AudioObjects.system, Self.devices)] + objects.map { ($0, Self.isRunning) })
        }
    }
}

private enum Cameras {
    static let system = CMIOObjectID(kCMIOObjectSystemObject)
    static let list = address(kCMIOHardwarePropertyDevices)
    static let isRunning = address(kCMIODevicePropertyDeviceIsRunningSomewhere)

    static var all: [CMIOObjectID] {
        var address = list
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        var found = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &found) == noErr else {
            return []
        }
        return Array(found.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size))
    }

    static var isAnyOn: Bool {
        all.contains { camera in
            var address = isRunning
            var isOn: UInt32 = 0
            var used: UInt32 = 0
            let size = UInt32(MemoryLayout<UInt32>.size)
            return CMIOObjectGetPropertyData(camera, &address, 0, nil, size, &used, &isOn) == noErr
                && isOn != 0
        }
    }

    private static func address(_ selector: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(selector),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }
}

/// Tells when a camera goes on or off, comes or goes.
@MainActor
private final class CameraListener {
    private var id: UInt = 0
    private var facts: [(CMIOObjectID, CMIOObjectPropertyAddress)] = []

    init(_ onChange: @escaping @MainActor () -> Void) {
        id = Relays.add { [weak self] in
            self?.follow()
            onChange()
        }
        follow()
    }

    func stop() {
        remove()
        Relays.remove(id)
    }

    private func follow() {
        let next = [(Cameras.system, Cameras.list)] + Cameras.all.map { ($0, Cameras.isRunning) }
        guard next.map(\.0) != facts.map(\.0) else { return }
        remove()
        facts = next
        for (object, address) in facts {
            var address = address
            CMIOObjectAddPropertyListener(object, &address, cameraChanged, context)
        }
    }

    private func remove() {
        for (object, address) in facts {
            var address = address
            CMIOObjectRemovePropertyListener(object, &address, cameraChanged, context)
        }
        facts = []
    }

    private var context: UnsafeMutableRawPointer? { UnsafeMutableRawPointer(bitPattern: id) }
}

private func cameraChanged(
    _: CMIOObjectID, _: UInt32, _: UnsafePointer<CMIOObjectPropertyAddress>?,
    _ context: UnsafeMutableRawPointer?
) -> OSStatus {
    Relays.call(context)
    return noErr
}
