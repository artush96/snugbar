import AppKit
import SnugbarCore

/// A deleted app with files left, and the name people know.
struct OrphanApp: Identifiable, Equatable, Sendable {
    let orphan: Orphan
    let name: String
    var id: String { orphan.id }
    var identity: AppIdentity { AppIdentity(bundleID: id, name: name, path: "") }
}

/// Only reads names of files, and the IDs of what is installed.
enum OrphanFinder {
    /// Plug-ins and programs outside of the Applications folders.
    private static let bundleFolders = [
        "Library/PreferencePanes", "Library/QuickLook", "Library/Screen Savers", "Library/Services",
        "Library/Input Methods", "Library/Internet Plug-Ins", "Library/Audio/Plug-Ins/HAL",
        "Library/Audio/Plug-Ins/Components", "Library/Audio/Plug-Ins/VST3", "Library/Extensions",
        "Library/SystemExtensions", "Library/Application Support", "Library/PrivilegedHelperTools",
    ]

    /// - Parameter isKnown: whether macOS knows an app with this ID, wherever it is.
    static func find(
        apps: [AppIdentity], running: Set<String>, home: String, root: String,
        isKnown: @Sendable (String) -> Bool
    ) -> (apps: [OrphanApp], installed: Set<String>) {
        var installed = running.union(
            apps.flatMap { [$0.bundleID] + $0.parts + $0.groups.map { LeftoverRules.plainID($0) } })
        for start in [home, root] {
            for folder in bundleFolders {
                let folder = start + "/" + folder
                for name in Files.names(in: folder) {
                    if let id = Bundle(path: folder + "/" + name)?.bundleIdentifier { installed.insert(id) }
                }
            }
            // A program that starts by itself, as long as it exists.
            for folder in ["Library/LaunchAgents", "Library/LaunchDaemons"] {
                let folder = start + "/" + folder
                for name in Files.names(in: folder) {
                    guard let data = FileManager.default.contents(atPath: folder + "/" + name),
                        let job = LaunchJob(data), let program = job.program, FileMark(program) != nil
                    else { continue }
                    installed.insert(job.label)
                }
            }
        }
        var entries: [(place: LibraryPlace, name: String)] = []
        for place in OrphanRules.places {
            for name in Files.names(in: home + "/" + place.folder) { entries.append((place, name)) }
        }
        // Everything macOS knows by the ID or by the ID of the app around it.
        for entry in entries {
            let parts = LeftoverRules.plainID(entry.name, keepsCase: true).split(separator: ".")
            guard parts.count >= 3, parts[0] != "group", !entry.name.contains("com.apple.") else { continue }
            for count in 3...parts.count {
                let id = parts.prefix(count).joined(separator: ".")
                if !installed.contains(id), isKnown(id) { installed.insert(id) }
            }
        }
        let found = OrphanRules.find(entries, installed: installed).map { orphan in
            OrphanApp(orphan: orphan, name: name(of: orphan, home: home))
        }
        return (found, installed)
    }

    /// macOS remembers the name of an app for its folder in Containers.
    private static func name(of orphan: Orphan, home: String) -> String {
        let path = home + "/" + LibraryPlace.containers.folder + "/" + orphan.id
        let shown = FileManager.default.displayName(atPath: path)
        return orphan.places.contains(.containers) && FileMark(path) != nil && shown != orphan.id
            ? shown : OrphanRules.name(of: orphan.id)
    }

    @Sendable static func isKnown(_ id: String) -> Bool {
        NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id).contains {
            let path = $0.path(percentEncoded: false)
            return !Files.isInTrash(path) && FileManager.default.fileExists(atPath: path)
        }
    }
}
