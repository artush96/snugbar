import Foundation
import Observation

struct AppleShortcut: Identifiable, Equatable, Sendable {
    let id: String
    let name: String

    /// Reads a line such as `Morning (8C3E…-…)` from `shortcuts list --show-identifiers`.
    init?(line: String) {
        guard line.hasSuffix(")"), let open = line.lastIndex(of: "(") else { return nil }
        let id = String(line[line.index(after: open)...].dropLast())
        let name = line[..<open].trimmingCharacters(in: .whitespaces)
        guard UUID(uuidString: id) != nil, !name.isEmpty else { return nil }
        self.id = id
        self.name = name
    }
}

/// The user's shortcuts from Apple's Shortcuts app, through its command line tool.
@MainActor
@Observable
final class ShortcutsCatalog {
    enum State: Equatable {
        case loading, failed
        case loaded([AppleShortcut])
    }

    nonisolated private static let tool = URL(filePath: "/usr/bin/shortcuts")
    private static let listTimeout = Duration.seconds(5)

    private(set) var state = State.loading

    func refresh() async {
        state = .loading
        guard
            let output = await CommandTool.run(
                Self.tool, ["list", "--show-identifiers"], timeout: Self.listTimeout)
        else {
            state = .failed
            return
        }
        state = .loaded(output.split(separator: "\n").compactMap { AppleShortcut(line: String($0)) })
    }

    /// No timeout: a shortcut may wait for the user.
    /// - Parameter file: what the shortcut works on.
    static func run(_ id: String, file: String? = nil) async throws(ActionFailure) {
        let input = file.map { ["--input-path", $0] } ?? []
        // One started by a rule must not hold up the others for good.
        let timeout = file == nil ? nil : Duration.seconds(300)
        guard await CommandTool.run(tool, ["run", id] + input, timeout: timeout) != nil else {
            throw .shortcutFailed
        }
    }
}
