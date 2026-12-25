import Foundation
import Observation

/// The text of the Notes widget. The user wrote it, so it stays also when the widget or the Dock goes.
@MainActor
@Observable
final class DockNote {
    private(set) var hasFailed = false
    var text = "" {
        didSet { if text != oldValue, !isLoading { saveSoon() } }
    }
    /// What fits on the widget.
    var firstLine: String {
        text.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
    }

    @ObservationIgnored private let file: URL
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var isLoading = false
    /// A file that can't be read must not be replaced by an empty one.
    @ObservationIgnored private var canSave = false
    @ObservationIgnored private var saving: Task<Void, Never>?

    init(file: URL = ConfigStore.defaultFile.deletingLastPathComponent().appending(path: "Dock/note.txt")) {
        self.file = file
    }

    /// Only when the widget is there.
    func load() {
        guard !isLoaded else { return }
        isLoaded = true
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else {
            canSave = true
            return
        }
        guard let data = try? Data(contentsOf: file), let found = String(data: data, encoding: .utf8) else {
            hasFailed = true
            return
        }
        isLoading = true
        text = found
        isLoading = false
        canSave = true
    }

    private func saveSoon() {
        saving?.cancel()
        saving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { self?.save() }
        }
    }

    /// At once, when the card closes or Snugbar ends.
    func save() {
        guard saving != nil else { return }
        saving?.cancel()
        saving = nil
        guard canSave else {
            hasFailed = true
            return
        }
        do {
            try Files.writePrivately(Data(text.utf8), to: file)
            if hasFailed { hasFailed = false }
        } catch {
            Log.actions.error("The note was not saved: \(error.localizedDescription, privacy: .private)")
            hasFailed = true
        }
    }
}
