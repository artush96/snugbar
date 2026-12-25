import Foundation
import Security

enum UpdateFailure: Error, Equatable {
    /// The one that runs.
    case isSame
    /// Not signed by the same maker, changed after signing, or another app.
    case notOurs
    case notSnugbar
    /// A damaged zip or disk image, one with a password, or one without an app.
    case notReadable
    /// The folder of the running app can't be changed.
    case notAllowed
    case didNotQuit
    /// The old one is back.
    case didNotStart
}

/// Replaces an app on the disk by a new version of itself. Nothing is changed before the new one proved that it comes from the same
/// maker, and the old one is kept until the new one runs.
struct AppUpdate: Sendable {
    let new: URL
    let old: URL

    static func bundleID(of app: URL) -> String? {
        let info = app.appending(path: "Contents/Info.plist")
        let values =
            (try? Data(contentsOf: info))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
        return values?["CFBundleIdentifier"] as? String
    }

    private static func code(at app: URL) -> SecStaticCode? {
        var code: SecStaticCode?
        return SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess ? code : nil
    }

    /// Whether macOS would take this app for a version of the old one, as it does for permissions.
    static func isNewVersion(_ app: URL, of old: URL) -> Bool {
        guard let code = code(at: app), let oldCode = Self.code(at: old) else { return false }
        var requirement: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(oldCode, [], &requirement) == errSecSuccess, let requirement
        else { return false }
        let flags = SecCSFlags(
            rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    func check() throws(UpdateFailure) {
        guard Files.plain(new.resolvingSymlinksInPath()) != Files.plain(old.resolvingSymlinksInPath()) else {
            throw .isSame
        }
        guard let id = Self.bundleID(of: new), id == Self.bundleID(of: old) else { throw .notSnugbar }
        guard Self.isNewVersion(new, of: old) else { throw .notOurs }
    }

    /// Copies the new version to a folder of its own on the disk of the old one. The old one can go on running.
    func prepare() throws(UpdateFailure) -> Prepared {
        try check()
        let folder: URL
        do {
            folder = try FileManager.default.url(
                for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: old, create: true)
        } catch { throw .notAllowed }
        let prepared = Prepared(folder: folder, app: folder.appending(path: old.lastPathComponent), old: old)
        do { try FileManager.default.copyItem(at: new, to: prepared.app) } catch {
            prepared.clear()
            throw .notAllowed
        }
        // The copy counts, not what lay there before.
        guard Self.isNewVersion(prepared.app, of: old) else {
            prepared.clear()
            throw .notOurs
        }
        Self.allowOpening(prepared.app)
        return prepared
    }

    struct Prepared: Sendable {
        /// Our own, with only the version that isn't used now.
        let folder: URL
        let app: URL
        let old: URL

        /// Both change places in one step. Again puts them back.
        func swap() throws(UpdateFailure) {
            guard renamex_np(Files.plain(app), Files.plain(old), UInt32(RENAME_SWAP)) == 0 else {
                throw .notAllowed
            }
        }

        func clear() { try? FileManager.default.removeItem(at: folder) }
    }

    /// macOS would open a downloaded app that the user didn't move by hand from a hidden place. Only for one that the user chose or
    /// opened, and that has the maker of the app it replaces.
    static func allowOpening(_ app: URL) {
        let name = "com.apple.quarantine"
        removexattr(Files.plain(app), name, XATTR_NOFOLLOW)
        let files = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)
        for case let file as URL in files ?? .init() {
            removexattr(Files.plain(file), name, XATTR_NOFOLLOW)
        }
    }
}
