import Foundation
import SnugbarCore

/// Something that could be removed.
struct CleanFound: Codable, Equatable, Identifiable, Sendable {
    let mark: FileMark
    let kind: CleanKind
    let name: String
    let size: Int64
    let changed: Date
    /// The app that should be closed first.
    let owner: String?
    var id: String { mark.path }
}

struct CleanOptions: Codable, Equatable, Sendable {
    var home = Files.home
    var kinds: Set<CleanKind>
    var projectFolders: [String]
    var excluded: [String]
    /// Bytes.
    var largeFrom: Int64
    var oldBefore: Date
    /// Bytes. Smaller things aren't worth a line.
    var smallest: Int64 = 1_000_000

    init(_ settings: CleanerSettings, now: Date = .now) {
        kinds = settings.kinds
        projectFolders = settings.projectFolders
        excluded = settings.excluded
        largeFrom = Int64(settings.largeFrom) * 1_000_000
        oldBefore = now.addingTimeInterval(-Double(settings.oldAfter) * 86_400)
    }
}

/// Looks for things to remove. It only reads. In the app it runs as a process of its own, so its memory is given back in
/// full when it ends.
struct CleanScan {
    static let argument = "--look-for-things-to-clean"
    private static let deepest = 7
    /// Folders that count as one file, and that hold a library of their own.
    private static let packages: Set = [
        "app", "photoslibrary", "musiclibrary", "tvlibrary", "imovielibrary", "fcpbundle", "logicx", "band",
        "xcodeproj", "xcworkspace", "framework", "bundle", "sparsebundle", "utm", "pvm", "vmwarevm",
    ]

    let options: CleanOptions
    let found: (CleanFound) -> Void

    /// The whole life of the scanning process.
    static func runAsProcess(_ text: String) -> Int32 {
        guard let options = try? JSONDecoder().decode(CleanOptions.self, from: Data(text.utf8)) else {
            return EX_USAGE
        }
        setpriority(PRIO_PROCESS, 0, 10)
        // Files that are only in the cloud must never be downloaded for this.
        setiopolicy_np(
            IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS,
            IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        let encoder = JSONEncoder()
        CleanScan(options: options) { found in
            guard var line = try? encoder.encode(found) else { return }
            line.append(0x0A)
            // When Snugbar is gone, nobody needs the rest.
            if (try? FileHandle.standardOutput.write(contentsOf: line)) == nil { exit(EX_IOERR) }
        }.run()
        return EX_OK
    }

    func run() {
        for rule in CleanRule.all where options.kinds.contains(rule.kind) { look(rule) }
        if options.kinds.contains(.projectBuilds) {
            for folder in options.projectFolders { lookForBuilds(in: folder, depth: 0) }
        }
        if options.kinds.contains(.oldDownloads) { lookForOldDownloads() }
        if options.kinds.contains(.largeFiles) {
            for name in Files.names(in: options.home) where name != "Library" && !name.hasPrefix(".") {
                lookForLargeFiles(in: options.home + "/" + name, depth: 0)
            }
        }
    }

    private func look(_ rule: CleanRule) {
        let path = options.home + "/" + rule.path
        guard rule.takesContents else {
            let name = (rule.path as NSString).lastPathComponent
            return add(
                path, rule.kind, name: name.hasPrefix(".") || name.hasPrefix("_") ? rule.path : name,
                owner: rule.owner)
        }
        for name in Files.names(in: path) where !name.hasPrefix(".") && !rule.leaves(rule.path + "/" + name) {
            if rule.kind == .appCaches {
                if CleanRule.isLeftAlone(cache: name) { continue }
                add(path + "/" + name, rule.kind, name: name, owner: name)
            } else {
                add(path + "/" + name, rule.kind, name: name, owner: rule.owner)
            }
        }
    }

    private func lookForBuilds(in folder: String, depth: Int) {
        guard depth <= Self.deepest else { return }
        let names = Files.names(in: folder)
        let siblings = Set(names)
        for name in names {
            let path = folder + "/" + name
            guard kind(of: path) == .folder else { continue }
            if ProjectRules.isBuild(name, siblings: siblings) {
                let project = (folder as NSString).lastPathComponent
                add(path, .projectBuilds, name: "\(project)/\(name)")
            } else if !name.hasPrefix("."), name != "node_modules" {
                lookForBuilds(in: path, depth: depth + 1)
            }
        }
    }

    private func lookForOldDownloads() {
        let folder = options.home + "/Downloads"
        for name in Files.names(in: folder) where !name.hasPrefix(".") {
            let url = URL(filePath: folder + "/" + name)
            let dates = try? url.resourceValues(forKeys: [
                .addedToDirectoryDateKey, .contentModificationDateKey, .contentAccessDateKey,
            ])
            let last = [
                dates?.addedToDirectoryDate, dates?.contentModificationDate, dates?.contentAccessDate,
            ]
            .compactMap(\.self).max()
            // Without a date it could be new.
            guard let last, last < options.oldBefore else { continue }
            add(folder + "/" + name, .oldDownloads, name: name)
        }
    }

    private func lookForLargeFiles(in path: String, depth: Int) {
        guard depth <= Self.deepest else { return }
        switch kind(of: path) {
        // Directly in the home folder nothing is ever removed.
        case .file(let size) where size >= options.largeFrom && depth > 0:
            add(path, .largeFiles, name: (path as NSString).lastPathComponent)
        case .folder where !Self.packages.contains((path as NSString).pathExtension.lowercased()):
            for name in Files.names(in: path) where !name.hasPrefix(".") && name != "node_modules" {
                lookForLargeFiles(in: path + "/" + name, depth: depth + 1)
            }
        default: break
        }
    }

    private enum Kind: Equatable {
        case file(Int64)
        case folder, other
    }

    /// Links and files that are only in the cloud are "other".
    private func kind(of path: String) -> Kind {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_flags & UInt32(SF_DATALESS) == 0 else { return .other }
        return switch info.st_mode & S_IFMT {
        case S_IFDIR: .folder
        case S_IFREG: .file(Int64(info.st_blocks) * 512)
        default: .other
        }
    }

    private func add(_ path: String, _ kind: CleanKind, name: String, owner: String? = nil) {
        guard self.kind(of: path) != .other, SafePaths(home: options.home).allows(path),
            !options.excluded.contains(where: {
                SafePaths.isInside(path, $0) || SafePaths.isInside($0, path)
            }), let mark = FileMark(path)
        else { return }
        let size = Files.size(path)
        guard size >= options.smallest else { return }
        let changed = try? URL(filePath: path).resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate
        found(
            CleanFound(
                mark: mark, kind: kind, name: name, size: size, changed: changed ?? .distantPast, owner: owner
            ))
    }
}

@MainActor
protocol CleanScanning: AnyObject {
    /// - Returns: false when it ended early.
    func scan(_ options: CleanOptions, found: @escaping @MainActor (CleanFound) -> Void) async -> Bool
    func stop()
}

/// Starts Snugbar a second time, only to scan. That process ends with the scan.
final class ScanProcess: CleanScanning {
    private var process: Process?
    private let program: URL?

    init(program: URL? = Bundle.main.executableURL) { self.program = program }

    func scan(_ options: CleanOptions, found: @escaping @MainActor (CleanFound) -> Void) async -> Bool {
        stop()
        guard let program, let data = try? JSONEncoder().encode(options) else { return false }
        let process = Process()
        let output = Pipe()
        process.executableURL = program
        process.arguments = [CleanScan.argument, String(decoding: data, as: UTF8.self)]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        process.qualityOfService = .utility
        let end = ProcessEnd(of: process)
        guard (try? process.run()) != nil else { return false }
        self.process = process
        do {
            for try await line in output.fileHandleForReading.bytes.lines {
                guard let item = try? JSONDecoder().decode(CleanFound.self, from: Data(line.utf8)) else {
                    continue
                }
                if self.process === process { found(item) }
            }
        } catch {
            process.terminate()
        }
        await end.wait()
        guard self.process === process else { return false }
        self.process = nil
        return process.terminationStatus == EX_OK
    }

    func stop() {
        process?.terminate()
        process = nil
    }
}
