import AppKit

/// The only place that checks or asks for the macOS permission.
@MainActor
enum Permission {
    static var isGranted: Bool { AXIsProcessTrusted() }

    /// Call only from a button: this adds Snugbar to the list and opens System Settings.
    static func request() {
        let prompt = "AXTrustedCheckOptionPrompt"
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        if let url = URL(string: pane) { NSWorkspace.shared.open(url) }
    }

    /// For pictures of windows.
    static var canSeeScreen: Bool { CGPreflightScreenCaptureAccess() }

    /// Call only from a button: this adds Snugbar to the list and opens System Settings.
    static func requestScreen() {
        CGRequestScreenCaptureAccess()
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        if let url = URL(string: pane) { NSWorkspace.shared.open(url) }
    }

    /// Shows which folders each app may open.
    static func openFolders() {
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders"
        if let url = URL(string: pane) { NSWorkspace.shared.open(url) }
    }

    static func openCamera() {
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
        if let url = URL(string: pane) { NSWorkspace.shared.open(url) }
    }

    /// Shows which apps have Full Disk Access.
    static func openFullAccess() {
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
        if let url = URL(string: pane) { NSWorkspace.shared.open(url) }
    }

    /// Shows which apps may use Finder.
    static func openAutomation() {
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
        if let url = URL(string: pane) { NSWorkspace.shared.open(url) }
    }

    static func openLoginItems() {
        let pane = "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
        if let url = URL(string: pane) { NSWorkspace.shared.open(url) }
    }

    /// Apple renamed this list in macOS 27.0 and again in 27.3.
    enum Era: Equatable {
        case accessibility, deviceControl, protectionOverride

        init(_ version: OperatingSystemVersion) {
            switch (version.majorVersion, version.minorVersion) {
            case (..<27, _): self = .accessibility
            case (27, ..<3): self = .deviceControl
            default: self = .protectionOverride
            }
        }

        static var current: Era { Era(ProcessInfo.processInfo.operatingSystemVersion) }
    }
}
