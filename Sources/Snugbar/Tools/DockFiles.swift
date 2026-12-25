import AppKit
import QuickLookThumbnailing
import SnugbarCore

/// What is in a folder of the Dock. Read when the user opens it, or for a stack.
enum DockFiles {
    struct Content: Sendable {
        let files: [URL]
        /// Also those that aren't shown.
        let count: Int
    }

    /// Off the main thread, because macOS may ask the user first.
    static func read(_ folder: String, order: DockFolder.Order, most: Int) async -> Content? {
        await Task.detached { list(folder, order: order, most: most) }.value
    }

    nonisolated static func list(_ folder: String, order: DockFolder.Order, most: Int) -> Content? {
        let keys: Set<URLResourceKey> = [
            .addedToDirectoryDateKey, .contentModificationDateKey, .creationDateKey,
            .localizedTypeDescriptionKey,
        ]
        guard
            let files = try? FileManager.default.contentsOfDirectory(
                at: URL(filePath: folder), includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
            )
        else { return nil }
        func byName(_ one: URL, _ two: URL) -> Bool {
            one.lastPathComponent.localizedStandardCompare(two.lastPathComponent) == .orderedAscending
        }
        let values = files.map { ($0, try? $0.resourceValues(forKeys: keys)) }
        func byDate(_ date: (URLResourceValues) -> Date?) -> [URL] {
            values.map { ($0.0, $0.1.flatMap(date) ?? .distantPast) }
                .sorted { $0.1 == $1.1 ? byName($0.0, $1.0) : $0.1 > $1.1 }.map(\.0)
        }
        let sorted: [URL] =
            switch order {
            case .name: files.sorted(by: byName)
            case .added: byDate(\.addedToDirectoryDate)
            case .changed: byDate(\.contentModificationDate)
            case .made: byDate(\.creationDate)
            case .kind:
                values.map { ($0.0, $0.1?.localizedTypeDescription ?? "") }
                    .sorted { $0.1 == $1.1 ? byName($0.0, $1.0) : $0.1 < $1.1 }.map(\.0)
            }
        return Content(files: Array(sorted.prefix(most)), count: files.count)
    }

    /// Not an app or another file that only looks like one.
    static func isFolder(_ file: URL) -> Bool {
        let values = try? file.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return values?.isDirectory == true && values?.isPackage != true
    }

    static func name(of file: URL) -> String {
        FileManager.default.displayName(atPath: file.path(percentEncoded: false))
    }

    /// A small picture of what is in the file, or its icon.
    @MainActor
    static func picture(of file: URL, side: CGFloat) async -> NSImage {
        let request = QLThumbnailGenerator.Request(
            fileAt: file, size: CGSize(width: side, height: side), scale: 2, representationTypes: .thumbnail)
        // As a number of pixels, because the picture itself can't leave its thread.
        if let picture = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
            return NSImage(cgImage: picture.cgImage, size: .zero)
        }
        return NSWorkspace.shared.icon(forFile: file.path(percentEncoded: false))
    }
}
