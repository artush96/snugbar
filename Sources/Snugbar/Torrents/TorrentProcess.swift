import Foundation
import SnugbarCore

/// The process that loads, seen from both sides. Commands and reports go through pipes, one in each line.
@MainActor
final class TorrentProcess {
    static let argument = "--torrents"
    private static let line = UInt8(ascii: "\n")

    private var process: Process?
    private var input: FileHandle?
    private var inbox = Data()
    private let program: URL?
    private let folder: URL
    var onReport: ((TorrentReport) -> Void)?
    /// It ended without being asked to.
    var onCrash: (() -> Void)?
    var isRunning: Bool { process != nil }

    init(folder: URL, program: URL? = Bundle.main.executableURL) {
        self.folder = folder
        self.program = program
    }

    func start() -> Bool {
        guard process == nil, let program else { return process != nil }
        let next = Process()
        let input = Pipe()
        let output = Pipe()
        next.executableURL = program
        next.arguments = [Self.argument, folder.path(percentEncoded: false)]
        next.standardInput = input
        next.standardOutput = output
        next.standardError = FileHandle.nullDevice
        // Writing to a process that just ended must not end Snugbar.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        output.fileHandleForReading.readabilityHandler = { [weak self, weak next] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let next, self.process === next else { return }
                    self.read(data)
                }
            }
        }
        next.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.process === ended else { return }
                    self.process = nil
                    self.input = nil
                    self.onCrash?()
                }
            }
        }
        guard (try? next.run()) != nil else { return false }
        process = next
        self.input = input.fileHandleForWriting
        inbox = Data()
        return true
    }

    func send(_ command: TorrentCommand) {
        guard let input, let data = try? JSONEncoder().encode(command) else { return }
        try? input.write(contentsOf: data + [Self.line])
    }

    /// It saves, says goodbye and ends by itself when its input is closed.
    func stop() {
        try? input?.close()
        input = nil
        process = nil
    }

    private func read(_ data: Data) {
        inbox.append(data)
        while let end = inbox.firstIndex(of: Self.line) {
            let line = inbox[inbox.startIndex..<end]
            inbox = Data(inbox[inbox.index(after: end)...])
            if let report = try? JSONDecoder().decode(TorrentReport.self, from: line) { onReport?(report) }
        }
    }

    // MARK: The other side

    static func runAsProcess(_ folder: String) -> Never {
        signal(SIGPIPE, SIG_IGN)
        // Snugbar decides when it ends.
        signal(SIGINT, SIG_IGN)
        let side = OtherSide(URL(filePath: folder))
        FileHandle.standardInput.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async { MainActor.assumeIsolated { side.take(data) } }
        }
        let timer = Timer(timeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { side.report() } }
        RunLoop.main.add(timer, forMode: .common)
        let activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Torrents")
        while true { withExtendedLifetime(activity) { RunLoop.main.run() } }
    }

    @MainActor
    private final class OtherSide {
        private let engine: TorrentEngine
        private var inbox = Data()
        private var last: TorrentReport?

        init(_ folder: URL) {
            engine = TorrentEngine(folder: folder)
            engine.start()
        }

        func report() {
            let next = engine.report
            guard next != last, let data = try? JSONEncoder().encode(next) else { return }
            last = next
            try? FileHandle.standardOutput.write(contentsOf: data + [TorrentProcess.line])
        }

        func take(_ data: Data) {
            guard !data.isEmpty else {
                engine.stop()
                // Time for the goodbyes to the trackers.
                return DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { exit(0) }
            }
            inbox.append(data)
            while let end = inbox.firstIndex(of: TorrentProcess.line) {
                let line = inbox[inbox.startIndex..<end]
                inbox = Data(inbox[inbox.index(after: end)...])
                if let command = try? JSONDecoder().decode(TorrentCommand.self, from: line) {
                    engine.run(command)
                }
            }
            report()
        }
    }
}
