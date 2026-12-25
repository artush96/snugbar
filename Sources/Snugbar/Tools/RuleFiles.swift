import AppKit
import PDFKit
import SnugbarCore
import UniformTypeIdentifiers

/// What a rule did to a file, with everything needed to undo it.
struct RuleStep: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case moved, copied, tagged, unpacked, trashed, ran, told }

    let kind: Kind
    var from: String
    /// Where it is now, or the tag.
    var to = ""
    /// The number of the file, so another one with the same name is never touched.
    var identity = ""
    /// In the list of removed files.
    var group: UUID?

    var canUndo: Bool { kind != .ran && kind != .told }
}

enum RuleFailure: String, Error, Codable, Sendable {
    case folderMissing, notAllowed, gone, notTrashed, archive, shortcut, other
}

/// Reads and moves files for the rules. Never replaces or deletes one.
@MainActor
struct RuleFiles {
    private nonisolated static let mostText = 1_000_000

    let home: String
    let removed: RemovedFiles
    let program: ArchiveProgram
    let tell: @MainActor (_ rule: String, _ file: String) -> Void
    let runShortcut: @MainActor (_ id: String, _ file: String) async -> Bool

    // MARK: Reading

    nonisolated static func facts(_ path: String, withSize: Bool) -> FileFacts? {
        var info = stat()
        // Links, and files that are only in the cloud, are left alone.
        guard lstat(path, &info) == 0, info.st_flags & UInt32(SF_DATALESS) == 0,
            [S_IFREG, S_IFDIR].contains(info.st_mode & S_IFMT)
        else { return nil }
        let url = URL(filePath: path)
        let values = try? url.resourceValues(forKeys: [
            .contentTypeKey, .addedToDirectoryDateKey, .contentAccessDateKey, .contentModificationDateKey,
            .creationDateKey, .tagNamesKey, .isPackageKey,
        ])
        let isFolder = info.st_mode & S_IFMT == S_IFDIR
        return FileFacts(
            name: url.lastPathComponent,
            kind: kind(values?.contentType, name: url.lastPathComponent, isFolder: isFolder),
            size: withSize ? (isFolder ? Files.size(path) : Int64(info.st_size)) : nil,
            added: values?.addedToDirectoryDate ?? values?.creationDate,
            changed: values?.contentModificationDate, opened: values?.contentAccessDate,
            sources: sources(of: path), tags: values?.tagNames ?? [])
    }

    nonisolated static func kind(_ type: UTType?, name: String, isFolder: Bool) -> FileKind {
        if ["dmg", "pkg", "mpkg"].contains((name as NSString).pathExtension.lowercased()) {
            return .installer
        }
        guard let type else { return isFolder ? .folder : .other }
        func isOne(of types: [UTType]) -> Bool { types.contains(where: type.conforms) }
        if isOne(of: [.application]) { return .app }
        if isOne(of: [.image]) { return .image }
        if isOne(of: [.audio]) { return .audio }
        if isOne(of: [.audiovisualContent]) { return .video }
        if isOne(of: [.archive]) || ArchiveRules.isArchive(name) { return .archive }
        if isOne(of: [.text, .pdf, .compositeContent, .spreadsheet, .presentation]) { return .document }
        return isFolder && !isOne(of: [.package]) ? .folder : .other
    }

    /// Browsers note where a file comes from.
    private nonisolated static func sources(of path: String) -> [String] {
        let name = "com.apple.metadata:kMDItemWhereFroms"
        let count = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard count > 0, count < mostText else { return [] }
        var data = Data(count: count)
        let read = data.withUnsafeMutableBytes {
            getxattr(path, name, $0.baseAddress, count, 0, XATTR_NOFOLLOW)
        }
        guard read == count else { return [] }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String] ?? []
    }

    nonisolated static func words(in path: String, kind: FileKind) -> String {
        let url = URL(filePath: path)
        switch kind {
        case .image: return WordReader.words(in: url)
        case .document where url.pathExtension.lowercased() == "pdf":
            return String((PDFDocument(url: url)?.string ?? "").prefix(mostText))
        case .document:
            guard
                (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.conforms(to: .text)
                    == true, let file = try? FileHandle(forReadingFrom: url)
            else { return "" }
            defer { try? file.close() }
            return String(decoding: (try? file.read(upToCount: mostText)) ?? Data(), as: UTF8.self)
        default: return ""
        }
    }

    /// The last time that something happened to it, also inside of a folder.
    nonisolated static func lastChange(_ path: String) -> Date? {
        guard let start = strdup(path) else { return nil }
        defer { free(start) }
        var starts: [UnsafeMutablePointer<CChar>?] = [start, nil]
        guard let walk = fts_open(&starts, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return nil }
        defer { fts_close(walk) }
        var last: Double = 0
        var count = 0
        while let entry = fts_read(walk), count < 5000 {
            count += 1
            guard Int32(entry.pointee.fts_info) != FTS_DP, let info = entry.pointee.fts_statp?.pointee else {
                continue
            }
            // Also changes when a file is moved here with its old date.
            last = max(last, Double(info.st_mtimespec.tv_sec), Double(info.st_ctimespec.tv_sec))
        }
        return last > 0 ? Date(timeIntervalSince1970: last) : nil
    }

    // MARK: Doing

    /// - Returns: the steps, and where the file is afterwards. Nil when it is gone from there.
    func run(
        _ action: RuleAction, on path: String, facts: FileFacts, rule: String
    ) async -> Result<(steps: [RuleStep], path: String?), RuleFailure> {
        guard let mark = FileMark(path) else { return .failure(.gone) }
        let name = (path as NSString).lastPathComponent
        let folder = (path as NSString).deletingLastPathComponent
        let date = facts.added ?? .now
        switch action.verb {
        case .move: return await move(mark, to: action.value, size: facts.size ?? 0, rule: rule)
        case .copy:
            return await copy(path, to: action.value).map { ([$0], path) }
        case .sortByMonth: return await sort(mark, into: folder + "/" + NamePattern.month(date))
        case .sortByKind: return await sort(mark, into: folder + "/" + Strings.folderName(of: facts.kind))
        case .rename:
            let new = NamePattern.apply(action.value, to: name, date: date)
            if new == name { return .success(([], path)) }
            return place(mark, in: folder, name: new)
        case .tag:
            guard !facts.tags.contains(action.value) else { return .success(([], path)) }
            guard Self.setTags(facts.tags + [action.value], of: path) else { return .failure(.notAllowed) }
            return .success(
                ([RuleStep(kind: .tagged, from: path, to: action.value, identity: mark.identity)], path))
        case .unpack:
            guard
                let result = try? await program.unpack(
                    ArchiveProgram.Request(file: URL(filePath: path), folder: URL(filePath: folder))),
                result.isComplete
            else { return .failure(.archive) }
            let place = result.place.path(percentEncoded: false)
            return .success(
                (
                    [
                        RuleStep(
                            kind: .unpacked, from: path, to: place, identity: FileMark(place)?.identity ?? "")
                    ], path
                ))
        case .trash:
            return await trash(mark, size: facts.size ?? 0, rule: rule).map { ([$0], nil) }
        case .shortcut:
            guard await runShortcut(action.value, path) else { return .failure(.shortcut) }
            return .success(([RuleStep(kind: .ran, from: path)], path))
        case .tell:
            tell(rule, name)
            return .success(([RuleStep(kind: .told, from: path)], path))
        }
    }

    private func trash(_ mark: FileMark, size: Int64, rule: String) async -> Result<RuleStep, RuleFailure> {
        guard await removed.remove([(mark, size)], title: rule).isEmpty, let group = removed.groups.first,
            group.files.contains(where: { $0.original.hasSuffix((mark.path as NSString).lastPathComponent) })
        else { return .failure(.notTrashed) }
        return .success(RuleStep(kind: .trashed, from: mark.path, identity: mark.identity, group: group.id))
    }

    private func place(
        _ mark: FileMark, in folder: String, name: String
    ) -> Result<(steps: [RuleStep], path: String?), RuleFailure> {
        guard let target = Files.move(mark.path, to: folder, name: name) else {
            return .failure([EACCES, EPERM].contains(errno) ? .notAllowed : .other)
        }
        return .success(
            ([RuleStep(kind: .moved, from: mark.path, to: target, identity: mark.identity)], target))
    }

    private func sort(
        _ mark: FileMark, into folder: String
    ) async -> Result<(steps: [RuleStep], path: String?), RuleFailure> {
        guard folder != mark.path, mkdir(folder, 0o755) == 0 || errno == EEXIST else {
            return .failure(.notAllowed)
        }
        return place(mark, in: folder, name: (mark.path as NSString).lastPathComponent)
    }

    private func move(
        _ mark: FileMark, to folder: String, size: Int64, rule: String
    ) async -> Result<(steps: [RuleStep], path: String?), RuleFailure> {
        // Never made here: the folder may be on a disk that isn't connected now.
        guard let device = Self.device(of: folder), let own = Self.device(of: mark.path) else {
            return .failure(.folderMissing)
        }
        if device == own { return place(mark, in: folder, name: (mark.path as NSString).lastPathComponent) }
        // To another disk: a copy, and the old file to the Trash when that worked.
        switch await copy(mark.path, to: folder) {
        case .failure(let failure): return .failure(failure)
        case .success(let step):
            switch await trash(mark, size: size, rule: rule) {
            case .success(let removal): return .success(([step, removal], step.to))
            case .failure(let failure):
                _ = await undo(step)
                return .failure(failure)
            }
        }
    }

    private func copy(_ path: String, to folder: String) async -> Result<RuleStep, RuleFailure> {
        guard Self.device(of: folder) != nil else { return .failure(.folderMissing) }
        let target = await Task.detached { () -> String? in
            let work = folder + "/.snugbar-" + UUID().uuidString
            do {
                try FileManager.default.copyItem(atPath: path, toPath: work)
                if let place = Files.move(work, to: folder, name: (path as NSString).lastPathComponent) {
                    return place
                }
            } catch {
                Log.actions.error("A rule didn't copy: \(error.localizedDescription, privacy: .private)")
            }
            // Only our own unfinished copy.
            try? FileManager.default.removeItem(atPath: work)
            return nil
        }.value
        guard let target, let mark = FileMark(target) else { return .failure(.notAllowed) }
        return .success(RuleStep(kind: .copied, from: path, to: target, identity: mark.identity))
    }

    nonisolated private static func device(of path: String) -> dev_t? {
        var info = stat()
        return stat(path, &info) == 0 ? info.st_dev : nil
    }

    private static func setTags(_ tags: [String], of path: String) -> Bool {
        (try? (URL(filePath: path) as NSURL).setResourceValue(tags, forKey: .tagNamesKey)) != nil
    }

    // MARK: Undoing

    /// - Returns: false when it stays as it is. Nothing is ever replaced.
    func undo(_ step: RuleStep) async -> Bool {
        switch step.kind {
        case .ran, .told: return true
        case .trashed:
            guard let group = step.group else { return false }
            return await removed.putBack(group)
        case .moved:
            guard FileMark(step.to)?.identity == step.identity,
                access((step.from as NSString).deletingLastPathComponent, F_OK) == 0
            else { return false }
            return renamex_np(step.to, step.from, UInt32(RENAME_EXCL)) == 0
        case .tagged:
            guard FileMark(step.from)?.identity == step.identity,
                let tags = Self.facts(step.from, withSize: false)?.tags
            else { return false }
            return Self.setTags(tags.filter { $0 != step.to }, of: step.from)
        case .copied, .unpacked:
            guard let mark = FileMark(step.to), mark.identity == step.identity else { return false }
            return await removed.remove([(mark, 0)], title: Strings.undo).isEmpty
        }
    }
}
