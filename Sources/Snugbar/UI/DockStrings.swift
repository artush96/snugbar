import Foundation
import SnugbarCore

extension Strings {
    static let dock = "Dock"
    static let toolDockNote = "A Dock of your own, with widgets beside the apps"
    static let dockPaneNote = "Apps, folders and widgets at an edge of the screen"
    static let dockUse = "Use Dock"
    static let dockUseNote = "Starts with the apps and folders of your Mac's Dock"
    static let dockHideApple = "Hide the Mac's Dock"
    static let dockHideAppleNote =
        "It blinks once, then only Snugbar's Dock is there. The Mac's Dock waits at another edge, so the two never open together. It comes back as it was when you turn this off, or when Snugbar quits or crashes."
    static let dockHideFailed = "The Mac's Dock could not be hidden safely, so nothing was changed."
    static let dockEscape =
        "If you ever have no Dock at all, for example after a power cut, press ⌥⌘D or open Snugbar again."
    static let dockHiding = "Hide this Dock"
    static let dockHidingNote = "Bring it back with the pointer at its edge"
    static let dockSize = "Dock size"
    static let dockHover = "Under the pointer"
    static let dockBadges = "Show badges"
    static let dockBadgesNote = "Reads them from the Mac's Dock. Needs the same permission as the trackpad"
    static let dockSide = "Edge of the screen"
    static let dockScreens = "Show on"
    static let dockScreensNote = "The same Dock on each, and each hides by itself"

    static func title(of side: DockSide) -> String {
        switch side {
        case .bottom: "Bottom"
        case .left: "Left"
        case .right: "Right"
        }
    }
    static func title(of screens: DockScreens) -> String {
        switch screens {
        case .main: "Main screen"
        case .all: "Every screen"
        }
    }

    static let dockPreviews = "Show windows above an app"
    static let dockPreviewsNote = "When the pointer rests on its icon. Click one to go there"
    static let dockMinimised = "Minimised"
    static let dockShowMinimised = "Show minimised windows"
    static let dockShowMinimisedNote =
        "Beside the Trash. With Stage Manager, macOS puts windows aside instead of minimising them"
    static let dockPictures = "Pictures of windows"
    static let dockPicturesNote =
        "Needs Screen Recording in System Settings. They are taken when you point at an app or switch to it, stay in memory and are never saved. Without it you see icons and titles"
    static let dockPicturesAllow = "Allow"
    static let dockPicturesOn = "Allowed"
    static let dockAllowPictures = "Allow pictures of windows…"
    static let dockCloseWindow = "Close Window"
    static let dockWidgets = "Widgets"
    static let dockItems = "Everything in the Dock"
    static let dockItemsNote =
        "In this order, from left to right. In the Dock itself you can drag anything to any place. A right-click has the same choices, and holding a widget opens its large card."
    static let dockReadAgain = "Take apps and folders from the Mac's Dock again"
    static let dockReadNote = "Replaces the order you made. Your widgets stay"
    static let dockRead = "Take over"
    static let dockAdd = "Add"
    static let dockAddTitle = "Add a split, a space or a widget"
    static let dockAddNote = "A split begins a Dock of its own. You can have as many as you like"
    static let dockAddBefore = "Add Before This"
    static let dockSplit = "Split"
    static let dockSpace = "Space"
    static let dockLine = "Line"
    static let dockJoin = "Join with the Dock Beside It"
    static let dockEmptyBar = "Empty Dock. Drag something here"
    static let dockKeep = "Keep in Dock"
    static let dockTakeOut = "Remove from Dock"
    static let dockOpen = "Open"
    static let dockOpenCard = "Open Large Card"
    static let dockShow = "Show in Finder"
    static let dockHideApp = "Hide"
    static let dockQuitApp = "Quit"
    static let dockTrash = "Trash"
    static let dockSettings = "Dock Settings…"
    static let dockEmptyFolder = "Nothing in it"
    static let dockNoFolder = "Can't be read"
    static let dockSpot = "Show In"
    static let dockSort = "Sort By"
    static let dockDisplay = "Display As"
    static let dockView = "View Content As"
    static let dockOpenInFinder = "Open in Finder"
    static let dockEmptyTrash = "Empty Trash"
    static let dockEmptyAsk = "Delete everything in the Trash?"
    static let dockEmptyNote = "This can't be undone. Finder does it, and may ask you once more."
    static let dockNoFinder =
        "Snugbar may not use Finder. Allow it in System Settings, Privacy & Security, Automation."
    static let dockTrashFailed = "Something could not be moved to the Trash"
    static let dockNote = "Note"
    static let dockNoteEmpty = "Write something down"
    static let dockNoteFailed = "Your note could not be read or saved. Nothing was replaced"
    static let meetingNow = "Now"
    static let meetingFree = "Free"
    static func meetingWhen(_ meeting: Meeting, at now: Date) -> String {
        let seconds = meeting.start.timeIntervalSince(now)
        if seconds <= 0 { return meetingNow }
        if seconds <= 3600 { return "In \(minutesLeft(seconds))" }
        let isToday = Calendar.current.isDate(meeting.start, inSameDayAs: now)
        return meeting.start.formatted(
            isToday ? .dateTime.hour().minute() : .dateTime.weekday(.abbreviated).hour().minute())
    }
    static func storage(_ free: Int64?) -> String {
        free.map { $0.formatted(.byteCount(style: .file, allowedUnits: [.gb, .tb])) } ?? "–"
    }
    static let dockDropTrash = "Move to Trash"
    static let dockEject = "Eject"
    static func dockEjectFailed(_ disk: String) -> String { "“\(disk)” is still in use and was not ejected" }
    static let dockBack = "Back"
    static func dockDrop(_ verb: DroppedFiles.Verb, _ folder: String) -> String {
        verb == .move ? "Move to \(folder)" : "Copy to \(folder)"
    }
    static func dockDropOpen(_ app: String) -> String { "Open with \(app)" }
    static func dockCopying(_ count: Int, _ folder: String) -> String {
        "Copying \(files(count)) to \(folder)…"
    }
    static func dockCopied(_ count: Int, _ folder: String) -> String {
        "Copied \(files(count)) to \(folder)"
    }
    static func dockDropFailed(_ count: Int) -> String {
        "\(files(count)) stayed where \(count == 1 ? "it was" : "they were")"
    }
    static func dockDropRefused(_ folder: String) -> String {
        "macOS didn't allow it. See Privacy & Security, Files and Folders, for \(folder)"
    }
    static let dockOpenCalendar = "Open Calendar"
    static let dockMonthBefore = "Month before"
    static let dockMonthAfter = "Next month"
    static let dockBatterySettings = "Battery Settings"
    static let dockNoBattery = "This Mac has no battery"
    static let dockPluggedIn = "The charger is connected"
    static let dockOnBattery = "On battery"

    static func dockBatteryLeft(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        return minutes < 60 ? "About \(minutes) min left" : "About \(minutes / 60) h \(minutes % 60) min left"
    }
    static func dockPutBack(_ name: String) -> String { "Put Back “\(name)”" }
    static func dockMoreInFinder(_ count: Int) -> String { "\(count) more in Finder" }
    static func dockStack(_ isStack: Bool) -> String { isStack ? "Stack" : "Folder" }

    static func title(of spot: DockSpot) -> String {
        switch spot {
        case .dock: "Dock"
        case .menuBar: "Menu Bar"
        case .both: "Dock and Menu Bar"
        }
    }
    static func title(of view: DockFolder.View) -> String {
        switch view {
        case .automatic: "Automatic"
        case .fan: "Fan"
        case .grid: "Grid"
        case .list: "List"
        }
    }
    static func title(of order: DockFolder.Order) -> String {
        switch order {
        case .name: "Name"
        case .added: "Date Added"
        case .changed: "Date Modified"
        case .made: "Date Created"
        case .kind: "Kind"
        }
    }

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
        case .meeting: "Next meeting"
        case .notes: "Notes"
        case .copies: "Last copies"
        case .network: "Network"
        case .storage: "Free storage"
        }
    }
    static func title(of hiding: DockHiding) -> String {
        switch hiding {
        case .smart: "When a window needs the room"
        case .fullScreen: "Only in full screen"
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
