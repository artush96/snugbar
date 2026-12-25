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
    /// Finder could move it, but the user doesn't let Snugbar use Finder.
    case finderNotAllowed
    /// A folder of another app. Not even Finder may move it for an app without Full Disk Access.
    case needsFullAccess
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
    typealias Finder = @Sendable ([String]) async -> FinderTrash.Answer

    private(set) var groups: [RemovedGroup] = []

    @ObservationIgnored private let file: URL
    @ObservationIgnored private let most: Int
    @ObservationIgnored private let home: String
    @ObservationIgnored private let root: String
    @ObservationIgnored private let trash: Trash
    @ObservationIgnored private let finder: Finder?
    @ObservationIgnored private let hasFullAccess: @Sendable () -> Bool
    @ObservationIgnored private let byHand: Bool

    /// - Parameters:
    ///   - most: how many groups are remembered.
    ///   - root: stands before the folders of the system. Tests use one of their own.
    ///   - trash: moves one file to the Trash and says where it went. Tests replace it.
    ///   - byHand: only for files that the user drags to the Trash one by one.
    ///   - finder: tries again what macOS refused. Nil when that should stay where it is.
    init(
        file: URL, most: Int = 20, home: String = Files.home, root: String = "",
        trash: @escaping Trash = RemovedFiles.moveToTrash,
        finder: Finder? = nil, hasFullAccess: @escaping @Sendable () -> Bool = { Files.hasFullAccess },
        byHand: Bool = false
    ) {
        self.byHand = byHand
        self.file = file
        self.most = most
        self.home = home
        self.root = root
        self.trash = trash
        self.finder = finder
        self.hasFullAccess = hasFullAccess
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
        func keep(_ file: RemovedFile, _ size: Int64) {
            group.files.append(file)
            group.size += size
            // After each one, so nothing is forgotten if Snugbar is stopped in between.
            groups.removeAll { $0.id == group.id }
            groups.insert(group, at: 0)
            groups = Array(groups.prefix(most))
            save()
        }
        for (mark, size) in items {
            let result = await Task.detached { [home, trash, byHand] in
                Self.remove(mark, home: home, except: except, byHand: byHand, trash: trash)
            }.value
            switch result {
            case .success(let removed): keep(removed, size)
            case .failure(let failure): failures.append((mark, failure))
            }
        }
        guard let finder else { return failures }
        if !hasFullAccess() {
            for index in failures.indices
            where failures[index].failure != .changed && isPrivate(failures[index].mark.path) {
                failures[index].failure = .needsFullAccess
            }
        }
        // All in one go, so macOS asks for the password only once.
        var tries: [(mark: FileMark, real: String, place: FilePlace)] = []
        for (mark, failure) in failures where failure != .changed && failure != .needsFullAccess {
            if case .success(let real) = Self.check(
                mark, home: home, root: root, except: except, withPassword: true, byHand: byHand),
                let place = FilePlace(real)
            {
                tries.append((mark, real, place))
            }
        }
        guard !tries.isEmpty else { return failures }
        let answer = await finder(tries.map(\.real))
        for (mark, real, place) in tries {
            guard let index = failures.firstIndex(where: { $0.mark == mark }) else { continue }
            if FileMark(real) != mark {
                failures.remove(at: index)
                // Its number tells where Finder put it.
                keep(
                    RemovedFile(original: real, trashed: place.path ?? ""),
                    items.first { $0.mark == mark }?.size ?? 0)
            } else {
                failures[index].failure = answer == .notAllowed ? .finderNotAllowed : .refused
            }
        }
        return failures
    }

    private func isPrivate(_ path: String) -> Bool {
        LibraryPlace.allCases.contains { $0.isPrivate && SafePaths.isInside(path, home + "/" + $0.folder) }
    }

    /// - Returns: the way to the file without links, when it may go.
    private nonisolated static func check(
        _ mark: FileMark, home: String, root: String = "", except: [String], withPassword: Bool = false,
        byHand: Bool = false
    ) -> Result<String, RemoveFailure> {
        let path = mark.path as NSString
        // Checked now and not when the list was made: the way there may lead somewhere else by now.
        guard let folder = Files.realPath(path.deletingLastPathComponent) else { return .failure(.changed) }
        let real = (folder as NSString).appendingPathComponent(path.lastPathComponent)
        let safe = SafePaths(home: home)
        let isAllowed =
            safe.allows(real) || byHand && safe.allowsByHand(real)
            || withPassword && real.hasPrefix(root)
                && safe.allowsWithPassword(String(real.dropFirst(root.count)))
        guard isAllowed,
            !except.contains(where: { SafePaths.isInside(real, $0) || SafePaths.isInside($0, real) })
        else { return .failure(.notAllowed) }
        return FileMark(mark.path) == mark ? .success(real) : .failure(.changed)
    }

    private nonisolated static func remove(
        _ mark: FileMark, home: String, except: [String], byHand: Bool, trash: Trash
    ) -> Result<RemovedFile, RemoveFailure> {
        let real: String
        switch check(mark, home: home, except: except, byHand: byHand) {
        case .success(let path): real = path
        case .failure(let failure): return .failure(failure)
        }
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
