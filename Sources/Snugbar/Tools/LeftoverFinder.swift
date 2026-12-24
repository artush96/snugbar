import AppKit
import Security
import SnugbarCore

/// A file that belongs, more or less surely, to one app.
struct LeftoverFile: Identifiable, Equatable, Sendable {
    let mark: FileMark
    let certainty: Leftover.Certainty
    /// Nil for the app itself.
    let reason: Leftover.Reason?
    /// Nil when macOS doesn't let Snugbar look inside.
    let size: Int64?
    /// Changing it needs the password, so it is only shown.
    let isSystem: Bool
    let isAgent: Bool
    var id: String { mark.path }
}

/// Everything here takes a moment and runs in the background.
enum LeftoverFinder {
    static let appFolders = ["/Applications", Files.home + "/Applications"]

    /// Apps that the user installed. Those of macOS can't be removed.
    static func apps(in folders: [String]) -> [AppIdentity] {
        var found: [AppIdentity] = []
        for folder in folders {
            for name in Files.names(in: folder) {
                let path = folder + "/" + name
                if name.hasSuffix(".app") {
                    if let app = identity(of: path) { found.append(app) }
                } else if !name.hasPrefix(".") {
                    // Some makers put their apps in a folder of their own.
                    found += Files.names(in: path).filter { $0.hasSuffix(".app") }
                        .compactMap { identity(of: path + "/" + $0) }
                }
            }
        }
        return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func identity(of path: String) -> AppIdentity? {
        guard let app = InstalledApp(url: URL(filePath: path)), !app.bundleID.hasPrefix("com.apple."),
            app.bundleID != Bundle.main.bundleIdentifier
        else { return nil }
        return AppIdentity(bundleID: app.bundleID, name: app.name, path: path, groups: groups(of: path))
    }

    /// The folders that an app shares with others of its maker, as written in its signature.
    private static func groups(of path: String) -> [String] {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(filePath: path) as CFURL, [], &code) == errSecSuccess, let code
        else { return [] }
        var info: CFDictionary?
        guard
            SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
                == errSecSuccess,
            let values = info as? [String: Any],
            let rights = values[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        else { return [] }
        return rights["com.apple.security.application-groups"] as? [String] ?? []
    }

    /// - Parameters:
    ///   - root: stands before the folders of the system. Tests use one of their own.
    ///   - canLookInside: false leaves out the size of folders for which macOS would ask.
    static func files(
        of app: AppIdentity, others: [AppIdentity], home: String, root: String = "", canLookInside: Bool
    ) -> [LeftoverFile] {
        var found: [LeftoverFile] = []
        func add(_ path: String, _ leftover: Leftover, _ place: LibraryPlace) {
            guard !found.contains(where: { $0.id == path }), let mark = FileMark(path) else { return }
            found.append(
                LeftoverFile(
                    mark: mark, certainty: leftover.certainty, reason: leftover.reason,
                    size: place.isPrivate && !canLookInside ? nil : Files.size(path),
                    isSystem: place.isSystem,
                    isAgent: place == .agents))
        }
        if let mark = FileMark(app.path) {
            found.append(
                LeftoverFile(
                    mark: mark, certainty: .sure, reason: nil, size: Files.size(app.path), isSystem: false,
                    isAgent: false))
        }
        for place in LibraryPlace.allCases {
            let folder = place.isSystem ? root + place.folder : home + "/" + place.folder
            for name in Files.names(in: folder) {
                guard let leftover = LeftoverRules.match(name, in: place, of: app, others: others) else {
                    continue
                }
                let path = folder + "/" + name
                add(path, leftover, place)
                guard leftover.reason == .maker else { continue }
                // Such as "Google/Chrome" for the app "Google Chrome".
                for child in Files.names(in: path)
                where [child, name + " " + child].contains(where: {
                    $0.lowercased() == app.name.lowercased()
                }) {
                    add(path + "/" + child, Leftover(certainty: .probable, reason: .itsName), place)
                }
            }
        }
        return found.sorted { ($0.certainty, $1.size ?? 0) < ($1.certainty, $0.size ?? 0) }
    }
}
