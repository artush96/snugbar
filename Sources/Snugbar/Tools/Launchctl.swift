import Foundation

/// Asks macOS about jobs that start by themselves. Names are always separate arguments, never part of a command.
struct Launchctl: Sendable {
    typealias Run = @Sendable ([String]) async -> String?

    let run: Run

    static let live = Launchctl { arguments in
        await CommandTool.run(
            URL(filePath: "/bin/launchctl"), arguments, timeout: .seconds(10))
    }

    /// Jobs of the user who is logged in.
    static let userDomain = "gui/\(getuid())"
}
