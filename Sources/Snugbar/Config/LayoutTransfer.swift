import AppKit
import SnugbarCore
import UniformTypeIdentifiers

/// Asks where to save or open a file of layouts.
@MainActor
enum LayoutTransfer {
    enum Failure: Error, Equatable {
        case notSaved
        case notReadable
        case notLayouts
        case newerVersion
    }

    private static var home: String {
        let path = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
        return path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    static func export(_ layouts: [PadLayout], name: String) throws(Failure) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = name.replacing(/[\/:]/, with: "-") + ".json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try encoder.encode(LayoutFile(exporting: layouts, home: home)).write(to: url, options: .atomic)
        } catch {
            Log.config.error("Export failed: \(error.localizedDescription, privacy: .private)")
            throw .notSaved
        }
    }

    /// - Returns: the layouts in the file the user chose, or nil when they cancelled.
    static func choose() throws(Failure) -> [PadLayout]? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return try read(url)
    }

    static func read(_ url: URL) throws(Failure) -> [PadLayout] {
        // One byte more than allowed is enough to know the file is too big.
        guard let file = try? FileHandle(forReadingFrom: url),
            let data = try? file.read(upToCount: LayoutFile.maxBytes + 1)
        else { throw .notReadable }
        do {
            return try LayoutFile.read(data, home: home)
        } catch {
            throw error == .newerVersion ? .newerVersion : .notLayouts
        }
    }
}
