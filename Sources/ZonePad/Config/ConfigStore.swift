import Foundation
import Observation
import ZonePadCore

/// Owns the user's layouts and settings: the only place that reads or writes the file.
@MainActor
@Observable
final class ConfigStore {
    enum Problem: Equatable {
        /// The file could not be read. It was kept under another name and the starter layouts are in use.
        case restoredStarter
        case notSaved
    }

    private struct FileVersion: Decodable { let version: Int }

    private static let undoLimit = 50
    private static let saveDelay = Duration.milliseconds(300)

    private(set) var configuration: Configuration
    private(set) var problem: Problem?
    private var undoStack: [Configuration] = []
    private var redoStack: [Configuration] = []

    @ObservationIgnored private let file: URL
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private var lastGroup: String?

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var settings: AppSettings { configuration.settings }

    nonisolated static var defaultFile: URL {
        URL.applicationSupportDirectory
            .appending(path: Bundle.main.bundleIdentifier ?? "ZonePad")
            .appending(path: "config.json")
    }

    init(file: URL = ConfigStore.defaultFile) {
        self.file = file
        do {
            let data = try Data(contentsOf: file)
            var loaded = try JSONDecoder().decode(Configuration.self, from: data)
            let isBeforeControlPad = try JSONDecoder().decode(FileVersion.self, from: data).version < 2
            if isBeforeControlPad { loaded.add(.controlPad) }
            configuration = loaded
            if isBeforeControlPad { saveSoon() }
        } catch CocoaError.fileReadNoSuchFile {
            configuration = .starter
        } catch {
            Log.config.error("Settings file is unreadable: \(String(describing: error), privacy: .private)")
            configuration = .starter
            problem = Self.setAside(file) ? .restoredStarter : .notSaved
        }
    }

    /// - Parameter group: edits in a row with the same group undo as one, such as typing a name.
    func edit(group: String? = nil, _ change: (inout Configuration) -> Void) {
        var next = configuration
        change(&next)
        guard next != configuration else { return }
        // Undo belongs to the layouts. It must never turn saving copies back on.
        if next.with(clipboardOf: configuration) == configuration {
            configuration = next
            saveSoon()
            return
        }
        if group == nil || group != lastGroup {
            undoStack.append(configuration)
            if undoStack.count > Self.undoLimit { undoStack.removeFirst() }
        }
        lastGroup = group
        redoStack = []
        configuration = next
        saveSoon()
    }

    func undo() { step(from: \.undoStack, to: \.redoStack) }
    func redo() { step(from: \.redoStack, to: \.undoStack) }

    /// Writes waiting changes now. Call before quitting.
    func flush() {
        guard pendingSave != nil else { return }
        save()
    }

    private func step(
        from source: ReferenceWritableKeyPath<ConfigStore, [Configuration]>,
        to target: ReferenceWritableKeyPath<ConfigStore, [Configuration]>
    ) {
        guard let next = self[keyPath: source].popLast() else { return }
        self[keyPath: target].append(configuration)
        lastGroup = nil
        configuration = next.with(clipboardOf: configuration)
        saveSoon()
    }

    private func saveSoon() {
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: Self.saveDelay)
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    private func save() {
        pendingSave?.cancel()
        pendingSave = nil
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(configuration).write(to: file, options: .atomic)
            problem = nil
        } catch {
            Log.config.error("Settings were not saved: \(error.localizedDescription, privacy: .private)")
            problem = .notSaved
        }
    }

    private static func setAside(_ file: URL) -> Bool {
        let stamp = Int(Date.now.timeIntervalSince1970)
        let copy = file.deletingLastPathComponent().appending(path: "config-unreadable-\(stamp).json")
        return (try? FileManager.default.moveItem(at: file, to: copy)) != nil
    }
}

extension Configuration {
    fileprivate func with(clipboardOf other: Configuration) -> Configuration {
        var copy = self
        copy.settings.clipboard = other.settings.clipboard
        return copy
    }
}
