import Foundation
import SnugbarCore
import UniformTypeIdentifiers

/// Gets the new version out of a zip or a disk image. Both are untrusted: only the app is copied out, into a folder of our own, and
/// nothing in it is opened before `AppUpdate` has agreed.
@MainActor
struct UpdatePackage {
    static let types: [UTType] = [.applicationBundle, .zip, .diskImage]
    private static let hdiutil = URL(filePath: "/usr/bin/hdiutil")
    private static let patience: Duration = .seconds(60)

    var folder = HandoverFiles().folder.appending(path: "Package")
    var archives = ArchiveProgram()

    private var place: String { Files.plain(folder) }
    private var image: URL { folder.appending(path: "Image") }

    /// - Returns: an app that may take the place of the old one. It is the chosen one itself, or a copy in our folder.
    func app(from file: URL, for old: URL) async throws(UpdateFailure) -> URL {
        let kind = file.pathExtension.lowercased()
        guard kind == "zip" || kind == "dmg" else {
            try await check(file, old)
            return file
        }
        await clear()
        do throws(UpdateFailure) {
            let app = kind == "zip" ? try await unzip(file, old) : try await copy(from: file, old)
            // The copy counts, and it has the maker of the running one. So macOS needn't ask about it again.
            try await check(app, old)
            AppUpdate.allowOpening(app)
            return app
        } catch {
            await clear()
            throw error
        }
    }

    /// Whether this app was taken out of a package.
    func holds(_ app: URL) -> Bool {
        Files.plain(app.resolvingSymlinksInPath()).hasPrefix(
            Files.plain(folder.resolvingSymlinksInPath()) + "/")
    }

    func clear() async {
        guard FileMark(place) != nil else { return }
        // Left open by a crash.
        await close()
        removeFolder()
    }

    /// Without looking for an open image: for the moment before the app ends.
    func removeFolder() { try? FileManager.default.removeItem(at: folder) }

    private func check(_ app: URL, _ old: URL) async throws(UpdateFailure) {
        let failure = await Task.detached { () -> UpdateFailure? in
            do throws(UpdateFailure) { try AppUpdate(new: app, old: old).check() } catch { return error }
            return nil
        }.value
        if let failure { throw failure }
    }

    private func makeFolder(_ folder: URL) throws(UpdateFailure) {
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch { throw .notAllowed }
    }

    // MARK: Zip

    private func unzip(_ file: URL, _ old: URL) async throws(UpdateFailure) -> URL {
        try makeFolder(folder)
        let result: ArchiveProgram.Result
        do throws(ArchiveFailure) {
            result = try await archives.unpack(
                ArchiveProgram.Request(file: file, folder: folder, alwaysMakesFolder: true))
        } catch { throw error == .noRoom || error == .notWritable ? .notAllowed : .notReadable }
        guard result.isComplete else { throw .notReadable }
        return try Self.find(in: result.place, old)
    }

    // MARK: Disk image

    private func copy(from file: URL, _ old: URL) async throws(UpdateFailure) -> URL {
        try makeFolder(image)
        // With an empty password from its input, an image that has one fails and doesn't ask in a window.
        let isOpen = await CommandTool.run(
            Self.hdiutil,
            [
                "attach", Files.plain(file), "-readonly", "-nobrowse", "-noautoopen", "-stdinpass",
                "-mountpoint",
                Files.plain(image),
            ], timeout: Self.patience)
        guard isOpen != nil else { throw .notReadable }
        do throws(UpdateFailure) {
            let app = try Self.find(in: image, old)
            let copy = folder.appending(path: app.lastPathComponent)
            let isCopied = await Task.detached {
                (try? FileManager.default.copyItem(at: app, to: copy)) != nil
            }.value
            guard isCopied else { throw .notAllowed }
            await close()
            return copy
        } catch {
            await close()
            throw error
        }
    }

    private var isImageOpen: Bool {
        var (inside, outside) = (stat(), stat())
        return stat(Files.plain(image), &inside) == 0 && stat(place, &outside) == 0
            && inside.st_dev != outside.st_dev
    }

    private func close() async {
        for force in [[], ["-force"]] where isImageOpen {
            _ = await CommandTool.run(
                Self.hdiutil, ["detach", Files.plain(image)] + force, timeout: Self.patience)
        }
    }

    /// At the top, or one folder down. Never through a link, such as the one to the Applications folder.
    static func find(in folder: URL, _ old: URL) throws(UpdateFailure) -> URL {
        func folders(in folder: URL) -> [URL] {
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
            let all = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            return (all ?? []).filter {
                let values = try? $0.resourceValues(forKeys: keys)
                return values?.isDirectory == true && values?.isSymbolicLink != true
            }
        }
        func isApp(_ file: URL) -> Bool { file.pathExtension.lowercased() == "app" }
        let top = folders(in: folder)
        let apps = top.filter(isApp) + top.filter { !isApp($0) }.prefix(20).flatMap(folders).filter(isApp)
        guard !apps.isEmpty else { throw .notReadable }
        let id = AppUpdate.bundleID(of: old)
        guard let id, let app = apps.first(where: { AppUpdate.bundleID(of: $0) == id }) else {
            throw .notSnugbar
        }
        return app
    }
}
