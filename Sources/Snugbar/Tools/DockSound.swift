import AppKit
import AudioToolbox
import Foundation

/// The sounds that macOS itself has for its Dock. They are played from where they lie and follow the user's choice for sound effects in
/// System Settings. Without the file it stays silent.
@MainActor
enum DockSound: String {
    case trash = "drag to trash"
    case takeOut = "poof item off dock"

    private static let folder =
        "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/dock/"
    private static var known: [DockSound: SystemSoundID] = [:]

    var file: URL { URL(filePath: Self.folder + rawValue + ".aif") }

    func play() {
        if let id = Self.known[self] { return AudioServicesPlaySystemSound(id) }
        var id = SystemSoundID(0)
        guard AudioServicesCreateSystemSoundID(file as CFURL, &id) == noErr else { return }
        Self.known[self] = id
        AudioServicesPlaySystemSound(id)
    }
}

/// Disks that are dragged to the Trash are ejected, as in the Dock of the Mac.
enum DockDisk {
    static func isDisk(_ url: URL) -> Bool {
        let keys: Set<URLResourceKey> = [
            .isVolumeKey, .volumeIsRootFileSystemKey, .volumeIsEjectableKey, .volumeIsRemovableKey,
            .volumeIsLocalKey,
            .volumeIsInternalKey,
        ]
        guard let values = try? url.resourceValues(forKeys: keys), values.isVolume == true,
            values.volumeIsRootFileSystem != true
        else { return false }
        return values.volumeIsEjectable == true || values.volumeIsRemovable == true
            || values.volumeIsLocal == false
            || values.volumeIsInternal == false
    }

    /// - Returns: false when something on it is still in use.
    static func eject(_ url: URL) async -> Bool {
        await Task.detached { (try? NSWorkspace.shared.unmountAndEjectDevice(at: url)) != nil }.value
    }
}
