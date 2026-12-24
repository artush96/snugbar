import Foundation
import os

/// Never log key codes, touch positions, app names or anything from the clipboard.
enum Log {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "ZonePad"
    static let input = Logger(subsystem: subsystem, category: "input")
    static let actions = Logger(subsystem: subsystem, category: "actions")
    static let clipboard = Logger(subsystem: subsystem, category: "clipboard")
    static let config = Logger(subsystem: subsystem, category: "config")
}
