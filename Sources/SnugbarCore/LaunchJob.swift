import Foundation

/// Something that macOS starts by itself, as its file describes it. The file is written by others, so nothing is trusted.
public struct LaunchJob: Equatable, Sendable {
    public enum Place: String, CaseIterable, Sendable {
        case user, everyone, system

        /// In the home folder, unless it starts with a slash.
        public var folder: String {
            switch self {
            case .user: "Library/LaunchAgents"
            case .everyone: "/Library/LaunchAgents"
            case .system: "/Library/LaunchDaemons"
            }
        }
    }

    public static let largestFile = 1_000_000

    public let label: String
    public let program: String?
    public let apps: [String]
    public let logs: [String]
    public let startsAtLogin: Bool
    public let staysRunning: Bool
    public let seconds: Int?
    public let isTimed: Bool

    /// - Returns: nil for a file that is damaged, empty or no job.
    public init?(_ data: Data) {
        guard data.count <= Self.largestFile,
            let values = try? PropertyListSerialization.propertyList(from: data, format: nil)
                as? [String: Any],
            let label = values["Label"] as? String, Self.isName(label)
        else { return nil }
        self.label = label
        let arguments = values["ProgramArguments"] as? [Any]
        program =
            (values["Program"] as? String) ?? (arguments?.first as? String)
            ?? (values["BundleProgram"] as? String)
        if let one = values["AssociatedBundleIdentifiers"] as? String {
            apps = [one]
        } else {
            apps = (values["AssociatedBundleIdentifiers"] as? [Any])?.compactMap { $0 as? String } ?? []
        }
        var logs: [String] = []
        for key in ["StandardErrorPath", "StandardOutPath"] {
            if let path = values[key] as? String, path.hasPrefix("/"), path != "/dev/null",
                !logs.contains(path)
            {
                logs.append(path)
            }
        }
        self.logs = logs
        startsAtLogin = values["RunAtLoad"] as? Bool ?? false
        staysRunning = values["KeepAlive"] as? Bool ?? (values["KeepAlive"] is [String: Any])
        seconds = (values["StartInterval"] as? Int).flatMap { $0 > 0 ? $0 : nil }
        isTimed = values["StartCalendarInterval"] != nil
    }

    /// A name is part of what we ask `launchctl` for, so odd ones are refused.
    static func isName(_ label: String) -> Bool {
        !label.isEmpty && label.count <= 200 && !label.hasPrefix("-")
            && label.unicodeScalars.allSatisfy { $0.value > 32 && $0.value != 127 && $0 != "/" }
    }
}

/// What `launchctl print` says about a job. Its text has no fixed form, so everything can be missing.
public struct LaunchState: Equatable, Sendable {
    public let isRunning: Bool?
    public let lastExit: Int?
    public let runs: Int?

    public init(_ text: String) {
        // Only the first level. Deeper ones describe parts, with words of their own.
        var values: [String: String] = [:]
        for line in text.split(separator: "\n") where line.hasPrefix("\t") && !line.hasPrefix("\t\t") {
            let sides = line.dropFirst().split(separator: "=", maxSplits: 1)
            guard sides.count == 2 else { continue }
            let key = sides[0].trimmingCharacters(in: .whitespaces)
            if values[key] == nil { values[key] = sides[1].trimmingCharacters(in: .whitespaces) }
        }
        switch values["state"] {
        case "running": isRunning = true
        case "not running", "waiting", "exited", "spawn scheduled": isRunning = false
        default: isRunning = nil
        }
        lastExit = values["last exit code"].flatMap { Int($0.prefix { $0.isNumber || $0 == "-" }) }
        runs = values["runs"].flatMap(Int.init)
    }

    /// The names that are turned off, from `launchctl print-disabled`.
    public static func turnedOff(_ text: String) -> Set<String> {
        Set(
            text.split(separator: "\n").compactMap { line in
                let sides = line.components(separatedBy: " => ")
                guard sides.count == 2,
                    ["disabled", "true"].contains(sides[1].trimmingCharacters(in: .whitespaces))
                else { return nil }
                return sides[0].trimmingCharacters(in: CharacterSet(charactersIn: "\t \""))
            })
    }
}

public enum JobStatus: Hashable, Sendable {
    /// The file can't be read as a job.
    case damaged
    case programMissing
    /// It ended with an error, again and again or the last time.
    case failing(Int)
    case running, waiting, off
    case unknown

    public var isBroken: Bool {
        switch self {
        case .damaged, .programMissing, .failing: true
        default: false
        }
    }

    /// - Parameters:
    ///   - state: nil when macOS hasn't loaded it.
    ///   - isProgramMissing: only when that is certain.
    public init(job: LaunchJob?, state: LaunchState?, isOff: Bool, isProgramMissing: Bool) {
        guard job != nil else {
            self = .damaged
            return
        }
        if isProgramMissing {
            self = .programMissing
        } else if state?.isRunning == true {
            self = .running
        } else if isOff {
            self = .off
        } else if let state {
            // A negative number means that a signal ended it, which is how macOS stops jobs.
            if let exit = state.lastExit, exit > 0 {
                self = .failing(exit)
            } else {
                self = state.isRunning == nil ? .unknown : .waiting
            }
        } else {
            self = .off
        }
    }
}
