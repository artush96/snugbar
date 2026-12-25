import SnugbarCore

extension Strings {
    static let dock = "Dock"
    static let toolDockNote = "A Dock of your own, with widgets beside the apps"
    static let dockPaneNote = "Apps, folders and widgets at the bottom of the screen"
    static let dockUse = "Use Dock"
    static let dockUseNote = "Starts with the apps and folders of your Mac's Dock"
    static let dockHideApple = "Hide the Mac's Dock"
    static let dockHideAppleNote =
        "It blinks once, then only Snugbar's Dock is there. It comes back as it was when you turn this off, or when Snugbar quits or crashes."
    static let dockHideFailed = "The Mac's Dock could not be hidden safely, so nothing was changed."
    static let dockEscape =
        "If you ever have no Dock at all, for example after a power cut, press ⌥⌘D or open Snugbar again."
    static let dockHiding = "Hide this Dock"
    static let dockHidingNote = "Bring it back with the pointer at the bottom edge"
    static let dockSize = "Dock size"
    static let dockHover = "Under the pointer"
    static let dockBadges = "Show badges"
    static let dockBadgesNote = "Reads them from the Mac's Dock. Needs the same permission as the trackpad"
    static let dockWidgets = "Widgets"
    static let dockWidgetsNote = "In this order. Some show what another tool does, and need it."
    static let dockItems = "Apps and folders"
    static let dockItemsNote =
        "Drag an icon to move it, or far up to take it out. Drop an app or a folder on the Dock to keep it there."
    static let dockReadAgain = "Take them from the Mac's Dock again"
    static let dockReadNote = "Replaces what you changed here"
    static let dockRead = "Take over"
    static let dockAddSpace = "Add a space"
    static let dockAdd = "Add"
    static let dockKeep = "Keep in Dock"
    static let dockTakeOut = "Remove from Dock"
    static let dockOpen = "Open"
    static let dockShow = "Show in Finder"
    static let dockHideApp = "Hide"
    static let dockQuitApp = "Quit"
    static let dockTrash = "Trash"
    static let dockSettings = "Dock Settings…"
    static let dockEmptyFolder = "Nothing in it"
    static let dockNoFolder = "Can't be read"

    static func dockNeeds(_ tool: ToolID) -> String { "Needs \(SettingsPane(tool).title)" }

    static func title(of widget: DockWidget) -> String {
        switch widget {
        case .clock: "Clock"
        case .battery: "Battery"
        case .activity: "Processor and memory"
        case .timer: "Timer"
        case .awake: keepAwake
        case .microphone: notchMicrophone
        case .mirror: mirror
        }
    }
    static func title(of hiding: DockHiding) -> String {
        switch hiding {
        case .smart: "When a window needs the room"
        case .never: "Never"
        case .always: "Always"
        }
    }
    static func title(of hover: DockHover) -> String {
        switch hover {
        case .rise: "Rise"
        case .grow: "Grow"
        case .none: "Nothing"
        }
    }
}
