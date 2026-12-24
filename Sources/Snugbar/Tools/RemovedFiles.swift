import Foundation
import Observation
import SnugbarCore

enum RemoveFailure: Error, Equatable, Sendable {
    /// Our own rules forbid it.
    case notAllowed
    /// It isn't the file any more that the user saw.
    case changed
    /// macOS wants more rights than Snugbar has.
    case refused
    case other
}

/// One file that was moved to the Trash, and where it is there.
struct RemovedFile: Codable, Equatable, Sendable {
    let original: String
    let trashed: String
}

struct RemovedGroup: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let date: Date
    let title: String
    var size: Int64
    var files: [RemovedFile]
}

/// The only place that removes files of the user. It always moves them to the Trash and remembers how to put them back.
@MainActor
@Observable
final class RemovedFiles {
    typealias Trash = @Sendable (URL) throws -> URL

    private static let most = 20

    private(set) var groups: [RemovedGroup] = []

    @ObservationIgnored private let file: URL
    @ObservationIgnored private let home: String
    @ObservationIgnored private let trash: Trash

    /// - Parameter trash: moves one file to the Trash and says where it went. Tests replace it.
    init(file: URL, home: String = Files.home, trash: @escaping Trash = RemovedFiles.moveToTrash) {
        self.file = file
        self.home = home
        self.trash = trash
        if let data = try? Data(contentsOf: file),
            let saved = try? JSONDecoder().decode([RemovedGroup].self, from: data)
        {
            groups = saved
        }
    }

    /// - Returns: what stayed, with the reason.
    func remove(
        _ items: [(mark: FileMark, size: Int64)], title: String, except: [String] = []
    ) async -> [(mark: FileMark, failure: RemoveFailure)] {
        var group = RemovedGroup(id: UUID(), date: .now, title: title, size: 0, files: [])
        var failures: [(mark: FileMark, failure: RemoveFailure)] = []
        for (mark, size) in items {
            let result = await Task.detached { [home, trash] in
                Self.remove(mark, home: home, except: except, trash: trash)
            }.value
            switch result {
            case .success(let removed):
                group.files.append(removed)
                group.size += size
                // After each one, so nothing is forgotten if Snugbar is stopped in between.
                groups.removeAll { $0.id == group.id }
                groups.insert(group, at: 0)
                groups = Array(groups.prefix(Self.most))
                save()
            case .failure(let failure): failures.append((mark, failure))
            }
        }
        return failures
    }

    private nonisolated static func remove(
        _ mark: FileMark, home: String, except: [String], trash: Trash
    ) -> Result<RemovedFile, RemoveFailure> {
        let path = mark.path as NSString
        // Checked now and not when the list was made: the way there may lead somewhere else by now.
        guard let folder = Files.realPath(path.deletingLastPathComponent) else { return .failure(.changed) }
        let real = (folder as NSString).appendingPathComponent(path.lastPathComponent)
        guard SafePaths(home: home).allows(real),
            !except.contains(where: { SafePaths.isInside(real, $0) || SafePaths.isInside($0, real) })
        else { return .failure(.notAllowed) }
        guard FileMark(mark.path) == mark else { return .failure(.changed) }
        do {
            let trashed = try trash(URL(filePath: real))
            return .success(RemovedFile(original: real, trashed: trashed.path(percentEncoded: false)))
        } catch let error as CocoaError
            where [.fileWriteNoPermission, .fileReadNoPermission].contains(error.code)
        {
            return .failure(.refused)
        } catch {
            Log.actions.error(
                "A file was not moved to the Trash: \(error.localizedDescription, privacy: .private)")
            return .failure(.other)
        }
    }

    /// Files that can't go back stay in the list. Nothing is ever replaced.
    /// - Returns: true when everything is back.
    func putBack(_ id: UUID) async -> Bool {
        guard let group = groups.first(where: { $0.id == id }) else { return false }
        let left = await Task.detached {
            group.files.filter { file in
                let manager = FileManager.default
                guard FileMark(file.original) == nil, FileMark(file.trashed) != nil else { return true }
                let folder = (file.original as NSString).deletingLastPathComponent
                do {
                    try manager.createDirectory(atPath: folder, withIntermediateDirectories: true)
                    try manager.moveItem(atPath: file.trashed, toPath: file.original)
                    return false
                } catch {
                    return true
                }
            }
        }.value
        if let index = groups.firstIndex(where: { $0.id == id }) {
            groups[index].files = left
            if left.isEmpty { groups.remove(at: index) }
        }
        save()
        return left.isEmpty
    }

    /// Only the list. The files stay in the Trash.
    func forget() {
        groups = []
        try? FileManager.default.removeItem(at: file)
    }

    private func save() {
        do {
            try Files.writePrivately(JSONEncoder().encode(groups), to: file)
        } catch {
            Log.config.error(
                "The list of removed files was not saved: \(error.localizedDescription, privacy: .private)")
        }
    }

    nonisolated static func moveToTrash(_ url: URL) throws -> URL {
        var trashed: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
        guard let trashed else { throw CocoaError(.fileWriteUnknown) }
        return trashed as URL
    }
}
