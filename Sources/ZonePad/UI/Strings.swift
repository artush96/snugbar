/// Every word the user sees. Supported locales: en.
enum Strings {
    static let appName = "ZonePad"

    static let previous = "Previous"
    static let playPause = "Play / Pause"
    static let next = "Next"
    static let mute = "Mute"
    static let volumeDown = "Volume down"
    static let volumeUp = "Volume up"
    static let screenshot = "Screenshot"
    static let lockScreen = "Lock screen"

    static let ready = "Hold right ⌘ to show the pad"
    static let paused = "Paused"
    static let quit = "Quit ZonePad"
    static let allowAccess = "Allow access"
    static let tryAgain = "Try again"

    static let permissionTitle = "Allow ZonePad to work"
    static let permissionReason =
        "macOS needs your permission so ZonePad can hold the pointer still, stop accidental clicks and run your actions."
    static let permissionPrivacy = "Touches are read only on this Mac, and only while you hold the key."
    static let openSettings = "Open System Settings"
    static let notNow = "Not now"
    static let stepOpen = "Open System Settings, Privacy & Security"

    static func stepChoose(_ era: Permission.Era) -> String {
        switch era {
        case .accessibility: "Choose Accessibility"
        case .deviceControl: "Choose Device Control and Data Access"
        case .protectionOverride: "Choose System & App Protection Override"
        }
    }

    static func stepAllow(_ era: Permission.Era) -> String {
        era == .protectionOverride
            ? "Add ZonePad, then choose Override System Protections" : "Turn on ZonePad"
    }

    static func problem(_ problem: PadModel.Problem) -> String {
        switch problem {
        case .needsPermission: "ZonePad needs your permission"
        case .trackpadUnavailable: "ZonePad can't read this trackpad"
        case .pointerGuardUnavailable: "macOS didn't let ZonePad hold the pointer"
        case .action(.appNotFound, let zone): "\(zone) isn't installed"
        case .action(.appDidNotOpen, let zone): "\(zone) didn't open"
        case .action(.eventNotCreated, let zone): "\(zone) didn't work"
        }
    }
}
