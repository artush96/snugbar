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
        let end = ProcessEnd(of: process)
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
        await end.wait()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}

/// Waits for a process without holding a thread. `waitUntilExit` can miss the end when it is called from a task, and then
/// waits forever.
struct ProcessEnd: Sendable {
    private let stream: AsyncStream<Never>

    /// Before the process is started.
    init(of process: Process) {
        let (stream, continuation) = AsyncStream<Never>.makeStream()
        self.stream = stream
        process.terminationHandler = { _ in continuation.finish() }
    }

    func wait() async {
        // In a task of its own, so a cancelled caller doesn't go on while the process still runs.
        await Task.detached { [stream] in
            for await _ in stream {}
        }.value
    }
}
