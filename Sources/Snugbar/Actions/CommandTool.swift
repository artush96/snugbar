import Foundation

/// Runs one of macOS's own command line tools.
enum CommandTool {
    /// - Returns: what the tool printed, or nil when it failed or took too long.
    static func run(_ tool: URL, _ arguments: [String], timeout: Duration?) async -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = tool
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            Log.actions.error(
                "A command line tool did not start: \(error.localizedDescription, privacy: .private)")
            return nil
        }
        let id = process.processIdentifier
        let limit = timeout.map { timeout in
            Task.detached {
                try await Task.sleep(for: timeout)
                kill(id, SIGTERM)
            }
        }
        let data = await Task.detached { () -> Data in
            (try? output.fileHandleForReading.readToEnd()) ?? Data()
        }.value
        limit?.cancel()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}
