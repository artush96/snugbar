import AppKit
import Observation

struct InstalledApp: Identifiable, Equatable, Sendable {
    let bundleID: String
    let name: String
    let path: String
    var id: String { bundleID }

    init?(url: URL) {
        guard url.pathExtension == "app", let bundleID = Bundle(url: url)?.bundleIdentifier else {
            return nil
        }
        self.bundleID = bundleID
        path = url.path(percentEncoded: false)
        let shown = FileManager.default.displayName(atPath: path)
        name = shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown
    }
}

/// Finds installed apps in the background: the first scan can take a few seconds.
@MainActor
@Observable
final class AppCatalog {
    private(set) var apps: [InstalledApp] = []
    private(set) var isLoading = false

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        apps = await Task.detached(priority: .userInitiated) { Self.scan() }.value
        isLoading = false
    }

    static func filter(_ apps: [InstalledApp], by text: String) -> [InstalledApp] {
        let query = text.trimmingCharacters(in: .whitespaces)
        return query.isEmpty ? apps : apps.filter { $0.name.localizedStandardContains(query) }
    }

    nonisolated static func scan() -> [InstalledApp] {
        let folders = [
            URL(filePath: "/Applications"), URL(filePath: "/System/Applications"),
            URL.homeDirectory.appending(path: "Applications"),
        ]
        var found: [String: InstalledApp] = [:]
        func add(_ url: URL) {
            guard let app = InstalledApp(url: url), found[app.bundleID] == nil else { return }
            found[app.bundleID] = app
        }
        for folder in folders {
            let files = FileManager.default.enumerator(
                at: folder, includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles, .skipsPackageDescendants])
            while let url = files?.nextObject() as? URL {
                if url.pathExtension == "app" { add(url) }
                if (files?.level ?? 0) >= 3 { files?.skipDescendants() }
            }
        }
        add(URL(filePath: "/System/Library/CoreServices/Finder.app"))
        return found.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// App icons, kept in memory. macOS drops them when memory runs low.
@MainActor
enum AppIcons {
    private static let cache = NSCache<NSString, NSImage>()

    static func icon(bundleID: String) -> NSImage? {
        if let known = cache.object(forKey: bundleID as NSString) { return known }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
        cache.setObject(icon, forKey: bundleID as NSString)
        return icon
    }
}
