import Foundation
import ImageIO
import UniformTypeIdentifiers
import ZonePadCore

/// The folder with pictures that were copied without a file, such as from a web page. Each has a folder of its own
/// with a random name. Copied files are never stored here, only linked.
struct ClipFiles: Sendable {
    let root: URL

    /// True when a file is there. Doesn't open it.
    static func exists(_ url: URL) -> Bool { flags(of: url) != nil }

    /// True for a file on this Mac that opens at once. Opening others could start a download from iCloud or a server.
    static func opensQuickly(_ url: URL) -> Bool {
        guard let flags = flags(of: url), flags & UInt32(SF_DATALESS) == 0 else { return false }
        return (try? url.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal == true
    }

    private static func flags(of url: URL) -> UInt32? {
        var info = stat()
        return lstat(url.path(percentEncoded: false), &info) == 0 ? info.st_flags : nil
    }

    static func picture(in folder: URL) -> URL { folder.appending(path: "image") }

    func folder(_ name: String) -> URL { root.appending(path: name) }

    func write(_ picture: Data, to folder: String) throws {
        let place = self.folder(folder)
        do {
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            try picture.write(to: Self.picture(in: place), options: .atomic)
        } catch {
            remove([folder])
            throw error
        }
    }

    func remove(_ folders: [String]) {
        for name in folders where !name.isEmpty { try? FileManager.default.removeItem(at: folder(name)) }
    }

    /// Removes folders that belong to no copy, for example after a crash.
    func removeAll(except known: Set<String>) {
        let names =
            (try? FileManager.default.contentsOfDirectory(atPath: root.path(percentEncoded: false))) ?? []
        remove(names.filter { UUID(uuidString: $0) != nil && !known.contains($0) })
    }

    // MARK: Opening

    /// Copies of stored pictures, made because other apps need a name with an ending. Removed when ZonePad ends.
    private static let exports = FileManager.default.temporaryDirectory
        .appending(path: "\(Bundle.main.bundleIdentifier ?? "ZonePad").opened")

    static func exportForOpening(_ picture: Data, name: String) -> URL? {
        guard let ending = type(of: picture)?.preferredFilenameExtension else { return nil }
        let folder = exports.appending(path: UUID().uuidString)
        let file = folder.appending(path: "\(name).\(ending)")
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try picture.write(to: file)
            return file
        } catch {
            return nil
        }
    }

    static func removeExports() { try? FileManager.default.removeItem(at: exports) }

    /// macOS doesn't call these programs, but they can start commands or other apps.
    private static let codeEndings: Set = [
        "terminal", "inetloc", "fileloc", "workflow", "action", "shortcut",
    ]

    /// Apps and scripts, which would start instead of being shown.
    static func runsCode(_ file: URL) -> Bool {
        // A link or alias opens what it points to.
        let file =
            (try? URL(resolvingAliasFileAt: file, options: [.withoutUI, .withoutMounting]))?
            .resolvingSymlinksInPath() ?? file
        guard let type = try? file.resourceValues(forKeys: [.contentTypeKey]).contentType else { return true }
        return codeEndings.contains(file.pathExtension.lowercased())
            || [UTType.application, .executable, .script].contains(where: type.conforms)
    }

    // MARK: Pictures

    /// Pixels of a picture, or nil when the data is not one.
    static func size(of picture: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(picture as CFData, nil),
            let values = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = values[kCGImagePropertyPixelWidth] as? Int,
            let height = values[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { return nil }
        return (width, height)
    }

    /// Many apps copy TIFF, which has no compression. PNG keeps every pixel in far less space.
    static func compact(_ picture: Data) -> Data {
        guard type(of: picture) == .tiff else { return picture }
        return convert(picture, to: .png) ?? picture
    }

    static func type(of picture: Data) -> UTType? {
        CGImageSourceCreateWithData(picture as CFData, nil).flatMap(CGImageSourceGetType)
            .flatMap { UTType($0 as String) }
    }

    static func convert(_ picture: Data, to type: UTType) -> Data? {
        let result = NSMutableData()
        guard let source = CGImageSourceCreateWithData(picture as CFData, nil),
            let target = CGImageDestinationCreateWithData(result, type.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImageFromSource(target, source, 0, nil)
        return CGImageDestinationFinalize(target) ? result as Data : nil
    }

    /// By name only: this never opens the file.
    static func kind(ofFileNamed name: String) -> ClipType {
        guard let type = UTType(filenameExtension: (name as NSString).pathExtension) else { return .file }
        if type.conforms(to: .image) { return .image }
        return type.conforms(to: .audiovisualContent) && !type.conforms(to: .audio) ? .video : .file
    }
}
