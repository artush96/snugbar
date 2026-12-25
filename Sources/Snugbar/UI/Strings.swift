import Foundation
import SnugbarCore
import UniformTypeIdentifiers

/// Every word the user sees. Supported locales: en.
enum Strings {
    static let appName = "Snugbar"

    static let previous = "Previous"
    static let playPause = "Play / Pause"
    static let next = "Next"
    static let mute = "Mute"
    static let volumeDown = "Volume down"
    static let volumeUp = "Volume up"
    static let screenshot = "Screenshot"
    static let lockScreen = "Lock screen"

    static let brightnessDown = "Brightness down"
    static let brightnessUp = "Brightness up"
    static let keyboardDown = "Keyboard light down"
    static let keyboardUp = "Keyboard light up"
    static let missionControl = "Mission Control"
    static let appWindows = "App windows"
    static let showDesktop = "Show desktop"
    static let copy = "Copy"
    static let paste = "Paste"
    static let cut = "Cut"
    static let undo = "Undo"
    static let redo = "Redo"
    static let selectAll = "Select all"
    static let find = "Find"
    static let save = "Save"
    static let newTab = "New tab"
    static let closeTab = "Close tab"
    static let screenshotScreen = "Full screenshot"
    static let spotlight = "Spotlight"

    static let everyday = "Everyday"
    static let editing = "Editing"
    static let newLayout = "New layout"
    static let empty = "Empty"
    static let missingLayout = "Missing layout"

    static func ready(_ key: String) -> String { "Hold \(key) to show the pad" }
    static func copyName(_ name: String) -> String { "\(name) copy" }
    static func layoutPosition(_ name: String, _ index: Int, _ count: Int) -> String {
        "\(name), layout \(index) of \(count)"
    }

    static let search = "Search"
    static let clearSearch = "Clear search"
    static let searchNothing = "No setting matches. Try a shorter word."
    static let trackpadGroup = "Trackpad"
    static let appGroup = "App"
    static let layoutsPane = "Layouts"
    static let padPane = "Pad"
    static let padPaneNote = "When the pad appears, and where you see it"
    static let gesturesPane = "Gestures"
    static let gesturesPaneNote = "What swipes and slides do while the pad is on"
    static let savingPane = "What to save"
    static let savingPaneNote = "Everything stays on this Mac"
    static let openingPane = "Open and paste"
    static let openingPaneNote = "How you reach your copies, and what choosing one does"
    static let storagePane = "Storage and privacy"
    static let storagePaneNote = "How long copies stay, and which apps are left out"
    static let generalPane = "General"
    static let generalPaneNote = "Snugbar itself"
    static let inspectorSubject = "What to change"
    static let buttonSubject = "Button"
    static let placeSubject = "Edge"
    static let layoutSubject = "Layout"
    static let newGrid = "New button grid"
    static let newControlPad = "New control pad"
    static let newClips = "Clips, your last copies"
    static let importMenu = "Import from a file…"
    static let moveLeft = "Move left"
    static let moveRight = "Move right"
    static let alwaysOnBadge = "Always on"
    static let alwaysOnMissing = "Add a control pad under Layouts first"
    static let changeInPad = "Change under Pad"
    static let on = "On"
    static let trackpadPadNote = "You can also turn it on or off from the menu bar menu"
    static let showing = "Showing it"
    static let onScreen = "On screen"
    static func holdHint(_ key: String) -> String { "Hold \(key)" }
    static let swipeSection = "Two-finger swipe"
    static let picturesSection = "Pictures"
    static let openingSection = "Open the history"
    static let choosingSection = "When you choose a copy"
    static let limitsSection = "Limits"
    static let privacySection = "Privacy"
    static let permission = "Permission"
    static let permissionRow = "Control this Mac"
    static let permissionRowNote = "Needed to hold the pointer still and run your actions"
    static let allowed = "Allowed"
    static let about = "About"
    static let version = "Version"
    static let update = "Update"
    static let updateLook = "Look for new versions"
    static let updateLookNote =
        "Asks GitHub once a day. Nothing about you is sent, but GitHub sees your internet address"
    static let updateNew = "New version"
    static let updateCheck = "Check now"
    static let updateDownload = "Open download page"
    static func updateGet(_ version: String) -> String { "Get Snugbar \(version)…" }
    @MainActor static func text(of versions: NewVersions) -> String {
        if let found = versions.found { return "Snugbar \(found) is out" }
        return switch versions.state {
        case .unknown: "Check now asks GitHub once"
        case .asking: "Asking GitHub…"
        case .newest: "You have the newest version"
        case .nothing: "No version has been released yet"
        case .failed: "GitHub didn't answer. Try again later"
        }
    }
    static let updateTitle = "Update Snugbar"
    static let updateChoose = "Choose…"
    static let updateRowNote =
        "Choose the new version: a disk image, a zip or the app. It takes this one's place and comes back by itself. Timers and settings go on"
    static let updateChecking = "Checking the new version…"
    static func updateOlder(_ version: String) -> String { "Go back to version \(version)?" }
    static func updateOlderNote(_ current: String) -> String {
        "You use \(current), which is newer. Settings that the older one doesn't know can get lost."
    }
    static let updateOlderUse = "Use Older Version"
    static let updateFailed = "Snugbar was not updated"
    static func updateAsk(_ name: String) -> String { "Update \(name)?" }
    static func updateNote(from old: String, to new: String, built: Date?) -> String {
        let versions = old == new ? "Both are version \(new)." : "Version \(old) becomes \(new)."
        let date = built.map { " This one was made \($0.formatted(date: .abbreviated, time: .shortened))." }
        return versions + (date ?? "")
            + " Snugbar closes and comes back by itself. Your settings and timers go on."
    }
    static func updated(_ version: String) -> String { "Snugbar was updated to \(version)" }
    static func text(of failure: UpdateFailure) -> String {
        switch failure {
        case .isSame: "This is the Snugbar that is running. Choose the new version."
        case .notOurs:
            "This copy is not from the same maker as the one you use, or it was changed. Nothing was replaced."
        case .notSnugbar: "This is another app, or another kind of Snugbar. Nothing was replaced."
        case .notReadable:
            "No Snugbar was found in this file, or it is damaged or locked. Download it again."
        case .notAllowed: "macOS didn't let Snugbar change its folder. Move the new version there in Finder."
        case .didNotQuit: "The running Snugbar didn't quit. Quit it yourself and try again."
        case .didNotStart: "The new version didn't start, so the one from before is back."
        }
    }
    static let licenseNote = "Open source, GPL-3.0"
    static let addLayout = "Add layout"
    static let duplicate = "Duplicate"
    static let delete = "Delete"
    static let layoutName = "Layout name"
    static let controlPad = "Control pad"
    static let layoutStyle = "Style"
    static let styleGrid = "Button grid"
    static let styleControls = "Control pad"
    static let top = "Top"
    static let bottomPlace = "Bottom"
    static let left = "Left"
    static let right = "Right"
    static func placeTitle(_ place: String) -> String { "\(place) edge" }
    static let slider = "Slider"
    static let buttons = "Buttons"
    static let slides = "What it changes"
    static let buttonCount = "How many"
    static func buttonTitle(_ number: Int) -> String { "Button \(number)" }
    static let offNote = "This place works as part of your normal trackpad."
    static let cancelOffered = "Move here and hold to cancel"
    static let cancelHolding = "Keep holding to cancel"
    static let cancelDone = "Cancelled"
    static let cancelNote = "Slid by mistake? Before you lift, move to the middle and hold to cancel."
    static let skipButtons = "Skip buttons at the ends"
    static func seconds(_ count: Int) -> String { "\(count) sec" }
    static func skipTitle(_ seconds: Int, forward: Bool) -> String {
        "\(forward ? "Forward" : "Back") \(seconds) seconds"
    }
    static let skipNote = "Tap an end to go back or forward. You can still slide from there."
    static let mediaNote =
        "Slide to see the new time, then lift to jump there. A full slide moves up to 10 minutes."
    static let trackpadArea = "Trackpad"
    static let controlsHint =
        "Click a place to change it. Drag a button onto another to swap them. The middle is always your normal trackpad."
    static let alwaysOn = "Always on"
    static let alwaysOnNote =
        "A control pad that works without the key. Start in the middle to use the trackpad as usual"
    static func alwaysOnNow(_ name: String) -> String { "\(name) is always on." }
    static let gridSize = "Grid size"
    static let moveUp = "Move up"
    static let moveDown = "Move down"
    static let orderHint = "Swiping follows this order. Drag to change it"
    static let importLayouts = "Import layouts"
    static let exportThis = "Export…"
    static let exportAll = "Export all layouts…"
    static let exportName = "Snugbar layouts"
    static let ok = "OK"
    static func importTitle(_ count: Int) -> String { count == 1 ? "Add 1 layout?" : "Add \(count) layouts?" }
    static let importNote =
        "Check what the buttons do before you add them, especially if the file came from someone else."
    static func addImported(_ count: Int) -> String { count == 1 ? "Add layout" : "Add layouts" }
    static func tooManyLayouts(_ limit: Int) -> String {
        "There isn't enough room. You can have up to \(limit) layouts, so delete some first."
    }
    static func problem(_ failure: LayoutTransfer.Failure) -> String {
        switch failure {
        case .notSaved: "The file couldn't be saved. Try another folder."
        case .notReadable: "The file couldn't be opened."
        case .notLayouts: "This file doesn't contain Snugbar layouts."
        case .newerVersion: "This file was made by a newer Snugbar. Update Snugbar to open it."
        }
    }
    static let autoTitle = "Use automatically in"
    static let autoEmpty = "Choose an app, and this layout opens first whenever that app is in front."
    static let autoNote = "This layout opens first in these apps. You can still swipe to the others."
    static let autoOneLayout =
        "Each app opens one layout. Adding an app here removes it from any other layout."
    static func removeApp(_ name: String) -> String { "Remove \(name)" }
    static func opensIn(_ names: [String]) -> String { "Opens in \(names.formatted())" }
    static let zonesHint = "Click a zone to change it. Drag one onto another to swap them."
    static let restoredStarter =
        "Your saved layouts couldn't be read, so Snugbar started fresh. The old file was kept beside the new one."
    static let notSaved = "Your changes couldn't be saved. Check that your disk has free space."

    static let name = "Name"
    static let icon = "Icon"
    static let automatic = "Automatic"
    static let action = "Action"
    static let width = "Width"
    static let widthNote = "The zones it covers are hidden, not deleted."
    static func columns(_ count: Int) -> String { count == 1 ? "1 column" : "\(count) columns" }
    static func steps(_ count: Int) -> String { count == 1 ? "1 action" : "\(count) actions" }
    static let stepsEmpty = "Add the actions this button should run."
    static let stepsNote = "They run from top to bottom. If one fails, the rest don't run."
    static let addStep = "Add action"
    static let remove = "Remove"
    static func optionsFor(_ name: String) -> String { "Options for \(name)" }
    static let clearZone = "Clear this zone"
    static let chooseApp = "Choose app"
    static let changeApp = "Change app"
    static let otherApp = "Choose another app…"
    static let searchApps = "Search apps"
    static let loadingApps = "Finding your apps…"
    static let noApps = "No app matches your search"
    static let cancel = "Cancel"
    static let chooseFile = "Choose file or folder"
    static let linkPlaceholder = "example.com"
    static let linkInvalid = "Enter a web address, such as example.com"
    static let record = "Record shortcut"
    static let recording = "Press the keys, or Esc to cancel"
    static let common = "Common shortcuts"
    static let noShortcuts = "You have no shortcuts yet. Create one in Apple's Shortcuts app."
    static let shortcutsFailed = "Your shortcuts couldn't be loaded"
    static let loading = "Loading…"
    static let onlyOneLayout = "Add another layout first"

    static let kindApp = "Open app"
    static let kindFile = "Open file"
    static let kindLink = "Open website"
    static let kindShortcut = "Keyboard"
    static let kindMedia = "Media"
    static let kindSystem = "macOS"
    static let kindAppleShortcut = "Shortcuts app"
    static let kindLayout = "Go to layout"
    static let openClipboard = "Open clipboard history"
    static func pasteCopy(_ number: Int) -> String {
        number == 1 ? "Paste last copy" : "Paste copy \(number)"
    }
    static let clipsLayout = "Clips"
    static let clipsTitle = "On the trackpad"
    static let clipsNote =
        "A layout whose buttons are your last copies. Hold the key, swipe to it and lift on a copy to paste it. Anyone who sees your screen can read them"
    static let clipsAdd = "Add clips layout"
    static let clipsAdded = "You have a layout with your last copies. Change it under Layouts"
    static let clipsNoRoom = "Delete a layout first. There is no room for another one"
    static let kindSequence = "Several actions"

    static let holdKeyTitle = "Hold this key"
    static let holdKeyNote = "Normal shortcuts with this key still work. Pressing another key hides the pad."
    static let functionNote =
        "macOS may also open emoji or dictation with this key. You can turn that off in Keyboard settings."
    static let rightCommand = "Right command"
    static let rightOption = "Right option"
    static let leftControl = "Left control"
    static let function = "Function"
    static let positionTitle = "Position"
    static let bottom = "Bottom of screen"
    static let besidePointer = "Beside pointer"
    static let lookTitle = "Show"
    static let lookFull = "Full layout"
    static let lookTouched = "Touched button"
    static let lookNothing = "Nothing"
    static let lookFullNote = "All buttons, while you hold the key"
    static let lookTouchedNote =
        "Only the button or slider under your finger, and the name of a layout you swipe to"
    static let lookNothingNote = "The buttons work without a picture"
    static func percent(_ share: Double) -> String { share.formatted(.percent.precision(.fractionLength(0))) }
    static let sizeTitle = "Size"
    static let small = "Small"
    static let medium = "Medium"
    static let large = "Large"
    static let swipeTitle = "Change layout"
    static let swipeNote = "Swipe left or up for the next layout while you hold the key."
    static let swipeNoteReversed = "Swipe right or down for the next layout while you hold the key."
    static let both = "All directions"
    static let horizontal = "Left and right"
    static let vertical = "Up and down"
    static let off = "Off"
    static let reverse = "Reverse direction"
    static let loop = "Loop layouts"
    static let loopNote = "After the last layout, go back to the first"
    static let edgesTitle = "Slide along an edge"
    static let edgesNote =
        "Hold the key, start at the very edge of the trackpad and slide up or down. A tap still presses the button. To cancel a slide, move to the middle and hold."
    static let leftEdge = "Left edge"
    static let rightEdge = "Right edge"
    static let volume = "Volume"
    static let brightness = "Brightness"
    static let keyboardLight = "Keyboard light"
    static let mediaSlider = "Media time"
    static func mediaTime(_ time: MediaTime?) -> String {
        guard let time else { return "–:––" }
        let pattern: Duration.TimeFormatStyle.Pattern =
            time.duration >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Duration.seconds(time.position.rounded(.down)).formatted(.time(pattern: pattern))
    }
    static let startTitle = "Start on"
    static let startFirst = "First layout"
    static let startLast = "Last used layout"
    static let tapFeedback = "Tap feedback"
    static let tapFeedbackNote = "Feel a light tick when your finger enters a zone"
    static let openAtLogin = "Open at login"
    static let openAtLoginNote = "Runs quietly in the menu bar"
    static let loginApproval = "macOS needs you to allow this in Login Items"
    static let loginFailed = "macOS didn't accept this change"
    static let openLoginItems = "Open Login Items"

    static let historyTitle = "Clipboard history"
    static let historyIntroTitle = "Keep what you copy?"
    static let historyIntro =
        "Snugbar can remember what you copy, with the app and the time, so you can find and paste it later. Files are remembered as links to where they are. New screenshots are added and ready to paste, so macOS may ask about your Desktop. The history stays on this Mac and is not encrypted. Copies marked as secret, such as from password apps, are never saved."
    static let historyTurnOn = "Turn on"
    static let historyEmptyTitle = "Nothing copied yet"
    static func historyEmpty(_ key: HistoryKey) -> String {
        let end = key == .off ? "" : " Open this window any time by pressing \(key.mark) twice."
        return "Copy something and it appears here.\(end)"
    }
    static let historyNothingFound = "Nothing found"
    static let historyNothingFoundNote = "Try fewer or shorter words."
    static let historyDeniedTitle = "macOS doesn't let Snugbar read the clipboard"
    static let historyDenied =
        "Open System Settings, Privacy & Security, and always allow Snugbar to paste from other apps."
    static let historyNotSaved = "The history could not be saved"
    static let historyGone = "This file was moved or deleted"
    static func imageTitle(width: Int, height: Int) -> String { "Image \(width) × \(height)" }
    static func filesTitle(_ first: String, others: Int) -> String {
        others == 0 ? first : "\(first) and \(others) more"
    }
    /// Found by the search, so "video" lists the videos.
    static func kindWords(forFileNamed name: String) -> String {
        switch ClipFiles.kind(ofFileNamed: name) {
        case .video: "file video"
        case .image: "file image"
        default:
            UTType(filenameExtension: (name as NSString).pathExtension)?.conforms(to: .audio) == true
                ? "file audio" : "file"
        }
    }
    static let historyOff = "New copies are not saved"
    static func historyKeys(returnPastes: Bool) -> String {
        returnPastes ? "Return pastes   ⌘Return copies" : "Return copies   ⌘Return pastes"
    }
    static let historyKeysCopyOnly = "Pasting needs your permission"
    static func title(of filter: HistoryFilter) -> String {
        switch filter {
        case .all: "All"
        case .pinned: historyPinned
        case .text: "Text"
        case .links: "Links"
        case .images: "Images"
        case .videos: "Videos"
        case .files: "Files"
        }
    }
    static let historyPinned = "Pinned"
    static let historyNoPins = "Choose a copy and press ⌘P to keep it here."
    static let historyNothingInFilter = "Other kinds of copies may match."
    static let historyShowAll = "Show all"
    static let historyActions = "Actions ⌘K"
    static func historyPaste(_ count: Int) -> String { count == 1 ? "Paste" : "Paste \(count) in order" }
    static func historyCopy(_ count: Int) -> String { count == 1 ? "Copy" : "Copy \(count)" }
    static let historyPlain = "Without formatting"
    static let historyWithFormatting = "With formatting"
    static let historyOpenLink = "Open link"
    static let historyWriteEmail = "Write email"
    static let historyShowInFinder = "Show in Finder"
    static let historyOpen = "Open"
    static let historyOpenHelp = "Open in its own app ⌘O"
    static let historyMoveUp = "Move up"
    static let historyMoveDown = "Move down"
    static let menuIconTitle = "Menu bar icon"
    static func title(of icon: MenuIcon) -> String {
        switch icon {
        case .grid: "Grid"
        case .touch: "Touch"
        case .clipboard: "Clipboard"
        case .squares: "Squares"
        case .command: "Command"
        }
    }
    static let historyPin = "Pin"
    static let historyUnpin = "Unpin"
    static let historyName = "Name…"
    static let historyNamePrompt = "Name for this copy"
    static let historyNameKeys = "Return saves   Esc cancels"
    static func historyDelete(_ count: Int) -> String { count == 1 ? "Delete" : "Delete \(count)" }
    static let historyDeleted = "Deleted"
    static let historyUndo = "Undo ⌘Z"
    static let historyUndoDelete = "Undo delete"
    static func historyMarked(_ count: Int) -> String { "\(count) chosen" }
    static let historyShortcut = "Or use a shortcut"
    static let historyShortcutUnsafe = "Use ⌘, ⌥ or ⌃ together with another key"
    static let historyShortcutTaken = "This shortcut can't be used. Another app may have it"
    static let historyPasting = "Text is pasted"
    static let historyPastingFormatted = "As it was copied"
    static let historyPastingPlain = "Without formatting"
    static let historyPastingNote = "⇧Return does the other one"
    static let historyPreview = "Preview at the pointer"
    static let historyPreviewNote = "Rest the pointer on a copy to see all of it, its app and its time"
    static let previewScreenshot = "Screenshot"
    static let previewOtherDevice = "Another device"
    static let historyUnreadableTitle = "The history can't be opened"
    static let historyUnreadable =
        "The disk may be full. Your saved copies are not deleted. Make some space, then open this window again."
    static func previewTime(_ date: Date, isExact: Bool) -> String {
        let formatter = DateFormatter()
        formatter.doesRelativeDateFormatting = true
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        let time = formatter.string(from: date)
        return isExact ? time : "Last used: \(time)"
    }
    static func previewFiles(_ count: Int) -> String { "\(count.formatted()) files" }
    static func previewLength(_ count: Int) -> String {
        count == 1 ? "1 character" : "\(count.formatted()) characters"
    }
    static let historyPause = "Pause saving copies"
    static let historyResume = "Resume saving copies"
    static let resume = "Resume"
    static let historyPaused = "Saving copies is paused"
    static let historyPausedNote = "What you copy now is not kept."
    static let historySkipNext = "Skip next copy"
    static let historyKeyTitle = "Press a key twice"
    static let historyKeyNote =
        "If Siri opens too, change its shortcut in System Settings, or choose another key here."
    static let historySave = "Save what I copy"
    static let historySaveNote =
        "Files are saved as links. Everything stays on this Mac. Copies marked as secret are never saved"
    static let screenshotsCopy = "Copy new screenshots"
    static let screenshotsCopyNote =
        "The file stays where it is, and the picture is ready to paste. Screen recordings only join the history"
    static let screenshotsDenied =
        "macOS doesn't let Snugbar see the folder with your screenshots. Allow it under Files & Folders"
    static let historyKinds = "What to keep"
    static let historyText = "Text"
    static let historyTextNote = "With its formatting"
    static let historyImages = "Images"
    static let historyImagesNote = "Pictures without a file, such as from a web page"
    static let historyFiles = "Files and videos"
    static let historyFilesNote = "Everything you copy in Finder, as links"
    static let historyWords = "Find words in images"
    static let historyWordsNote = "Search finds a picture by the text in it. It is read on this Mac"
    static let historyCopyWords = "Copy text from image"
    static let historyReturn = "Return"
    static let historyReturnPastes = "Pastes"
    static let historyReturnCopies = "Only copies"
    static let historyReturnNote = "⌘Return does the other one"
    static let historyOtherLimit = "Other…"
    static let set = "Set"
    static let historyAge = "Remove after"
    static let historyAgeNote = "Counted from the last time you copied or used it"
    static func age(_ days: Int) -> String {
        switch days {
        case 0: "Never"
        case 1: "1 day"
        case 7: "1 week"
        case 30: "1 month"
        case 365: "1 year"
        default: "\(days) days"
        }
    }
    static let historySpace = "Space for pictures"
    static let historySpaceNote = "Only for pictures without a file. When it is full, the oldest are removed"
    static func historySpaceUsed(_ used: Int) -> String {
        "\(used.formatted(.byteCount(style: .file, spellsOutZero: false))) of pictures"
    }
    static func historyCount(_ count: Int, limit: Int) -> String {
        let copies = count == 1 && limit == 0 ? "1 copy" : "\(count.formatted()) copies"
        return limit == 0 ? copies : "\(count.formatted()) of \(limit.formatted()) copies"
    }
    static let historyLimitNote = "Pinned copies don't count"
    static let historyLimitField = "Number of copies"
    static let historyClearButton = "Clear…"
    static let historyClearAsks = "Asks first, because this can't be undone"
    static func historyClearQuestion(_ count: Int) -> String {
        count == 1 ? "Delete 1 copy?" : "Delete \(count.formatted()) copies?"
    }
    static let addApp = "Add app…"
    static let chooseAction = "Choose an action"
    static let placeKind = "This edge is"
    static let clipsLayoutTitle = "Clips layout"
    static let clipsShow = "Show layout"
    static func gigabytes(_ count: Int) -> String { "\(count) GB" }
    static let historyExcluded = "Never save from these apps"
    static let historyExcludedNote = "Common password apps are always left out"
    static let historyClearsOnQuit = "Clear when quitting"
    static let historyClearsOnQuitNote = "Also when you shut down or restart the Mac. Pinned copies stay"
    static let historyLimit = "How many to keep"
    static let historyUnlimited = "Unlimited"
    static let historyClear = "Clear history"
    static let historyNothingToClear = "There is nothing to delete"
    static func title(of range: HistoryController.ClearRange) -> String {
        switch range {
        case .lastHour: "Last hour"
        case .lastDay: "Last 24 hours"
        case .unpinned: "All except pinned"
        case .everything: "Everything"
        }
    }
    static let historyClearNote = "They can't be brought back."
    static let commandTwice = "Command twice"
    static let optionTwice = "Option twice"
    static let controlTwice = "Control twice"
    static let historyClearFailed = "The history could not be cleared"
    static func historyRemove(_ count: Int) -> String {
        count == 1 ? "Delete the oldest copy?" : "Delete the \(count) oldest copies?"
    }

    static let padOff = "The trackpad pad is off"
    static let trackpadPad = "Trackpad pad"
    static let settings = "Settings"
    static let settingsMenu = "Settings…"
    static let quit = "Quit Snugbar"
    static let allowAccess = "Allow access"
    static let tryAgain = "Try again"

    static let permissionTitle = "Allow Snugbar to work"
    static let permissionReason =
        "macOS needs your permission so Snugbar can hold the pointer still, stop accidental clicks and run your actions."
    static let permissionPrivacy =
        "Touches are read only on this Mac and never stored. That happens while you hold the key, or all the time if you turn on an always-on layout."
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
            ? "Add Snugbar, then choose Override System Protections" : "Turn on Snugbar"
    }

    static func problem(_ problem: PadModel.Problem) -> String {
        switch problem {
        case .needsPermission: "Snugbar needs your permission"
        case .trackpadUnavailable: "Snugbar can't read this trackpad"
        case .pointerGuardUnavailable: "macOS didn't let Snugbar hold the pointer"
        case .action(.notFound, let zone): "\(zone) wasn't found on this Mac"
        case .action(.didNotOpen, let zone): "\(zone) didn't open"
        case .action(.shortcutFailed, let zone): "\(zone) didn't finish"
        case .action(.eventNotCreated, let zone): "\(zone) didn't work"
        case .action(.toolOff, let zone): "\(zone) needs a tool that is off. See Settings, Tools"
        case .action(.awake(let stop), _): awakeStopped(stop)
        case .action(.micRefused, _): micFailed
        case .action(.keysRefused, _): keysRefused
        }
    }

    static let toolsGroup = "Tools"
    static let toolsPane = "All tools"
    static let toolsPaneNote = "Turn on only what you use"
    static let toolsSearch = "Turn tools on or off"
    static let toolsFooter = "Everything below Clipboard history is loaded only while its switch is on."
    static let toolSettings = "Settings"
    static func settings(of tool: String) -> String { "Settings of \(tool)" }
    static let toolPadNote = "Buttons and sliders on your trackpad"
    static let toolHistoryNote = "Find and paste what you copied before"
    static let toolAwakeNote = "Stops your Mac from sleeping for as long as you choose"
    static let toolActionNote = "The tool must be on in Settings, All tools."

    static let toolMicNote = "Mutes your microphone in every app with one key"
    static let toolWatchNote = "Remembers which apps used your microphone or camera"
    static let toolMirrorNote = "A quick look at yourself before a call"
    static let toolMouseNote = "Wheel direction and extra buttons, only for a mouse"

    static let hide = "Hide Snugbar"
    static let editMenu = "Edit"
    static let windowMenu = "Window"
    static let closeWindow = "Close window"
    static let minimize = "Minimize"
    static let close = "Close"
    static let never = "Never"
    static let asMac = "As macOS does"
    static func afterSeconds(_ count: Int) -> String { "After \(count) seconds" }

    static let micMutePane = "Mic mute"
    static let micPaneNote = "For calls, in every app"
    static let micUse = "Use Mic mute"
    static let micUseNote = "Turning it off gives your microphone back as it was"
    static let micMuted = "Your microphone is muted"
    static let micLive = "Your microphone is on"
    static let micMute = "Mute microphone"
    static let micUnmute = "Unmute microphone"
    static let micFailed = "This microphone can't be muted by macOS. Mute it in the app you use"
    static let micShortcut = "Shortcut to mute or unmute"
    static let micHold = "Shortcut to hold"
    static let micHoldNote = "While muted, hold it to talk. While not muted, hold it to cough."
    static let micMessage = "Message on the screen"
    static let micMessageNote = "For a moment, each time it changes"
    static let micSign = "Icon in the menu bar while muted"
    static let micSignNote = "A crossed out microphone beside the Snugbar icon. Click it to unmute"
    static let micFooter =
        "This mutes the microphone in macOS, so your call app may still show you as unmuted. Quitting Snugbar unmutes what it muted."

    static let watchPane = "Mic and camera watch"
    static let watchPaneNote = "Who used them, when and for how long"
    static let watchUse = "Use Mic and camera watch"
    static let watchUseNote = "Turning it off also deletes the list"
    static let watchList = "Uses"
    static let watchEmpty = "Nothing yet. Uses appear here from now on."
    static let watchMic = "Watch the microphone"
    static let watchCamera = "Watch the camera"
    static let watchCameraNote = "macOS doesn't say which app uses it, so you see the app that was in front"
    static let watchTell = "Tell me about"
    static let watchAge = "Keep the list for"
    static let watchClear = "Clear the list"
    static let watchClearAsk = "Delete all finished uses from the list?"
    static let watchFooter =
        "The list stays on this Mac. Snugbar never listens or looks: it only asks macOS who does. It can't block an app."
    static func watchCount(_ count: Int) -> String { count == 1 ? "1 use saved" : "\(count) uses saved" }

    static func title(of tell: WatchSettings.Tell) -> String {
        switch tell {
        case .newApps: "Apps not in the list yet"
        case .always: "Every use"
        case .never: "Nothing"
        }
    }

    static func title(of device: WatchedDevice) -> String { device == .mic ? "Microphone" : "Camera" }

    static func name(of user: DeviceUser) -> String {
        guard let name = user.name else { return "Unknown app" }
        return user.isCertain ? name : "Probably \(name)"
    }

    static func uses(_ user: DeviceUser) -> String {
        "\(name(of: user)) \(user.isCertain ? "uses" : "is using") the \(title(of: user.device).lowercased())"
    }

    static func moment(_ use: DeviceUse) -> String {
        let start = use.start.formatted(date: .abbreviated, time: .shortened)
        return use.wasAway ? "\(start), while you were away" : start
    }

    static func length(of use: DeviceUse, isRunning: Bool) -> String {
        if isRunning { return "In use now" }
        guard let end = use.end else { return "Length unknown" }
        let seconds = max(end.timeIntervalSince(use.start).rounded(), 1)
        return Duration.seconds(seconds).formatted(
            .units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
    }

    static let mirror = "Mirror"
    static let mirrorPaneNote = "The camera is on only while the mirror is open"
    static let mirrorUse = "Use Mirror"
    static let mirrorUseNote = "macOS asks for the camera the first time you open it"
    static let mirrorLook = "Look at yourself"
    static let mirrorOpen = "Open mirror"
    static let mirrorPin = "Keep open"
    static let mirrorUnpin = "Don't keep open"
    static let mirrorShortcut = "Shortcut to open or close"
    static let mirrorCamera = "Camera to use"
    static let mirrorMissing = "Not connected now"
    static let mirrorFlip = "Like a real mirror"
    static let mirrorFlipNote = "When off, you see yourself as others do"
    static let mirrorShape = "Shape"
    static let rounded = "Rounded"
    static let circle = "Circle"
    static let mirrorSize = "Mirror size"
    static let mirrorCloses = "Close by itself"
    static let mirrorFooter =
        "It also closes with Esc or a click beside it. The pin keeps it open. Snugbar never saves a picture."
    static let mirrorRefused = "Snugbar may not use the camera"
    static let mirrorNoCamera = "No camera works right now"

    static func title(of size: MirrorSettings.Size) -> String {
        switch size {
        case .small: small
        case .medium: medium
        case .large: large
        }
    }

    static let mouse = "Mouse"
    static let mousePaneNote = "Your trackpad stays as it is"
    static let mouseUse = "Use Mouse"
    static let mouseUseNote = "Works only while a mouse is connected"
    static let mouseWorking = "A mouse is connected"
    static let mouseNone = "No mouse is connected"
    static let mouseRefused = "Snugbar needs your permission"
    static let mouseWheel = "Wheel"
    static let mouseReverse = "Scroll the other way"
    static let mouseReverseNote = "Opposite to the scroll direction in System Settings"
    static let mouseSideways = "Also sideways"
    static let mouseLines = "Lines for each click of the wheel"
    static let mouseButtons = "Buttons"
    static let mouseMiddle = "Middle button"
    static let mouseFourth = "Button 4"
    static let mouseFifth = "Button 5"
    static let mouseExcluded = "Leave these apps alone"
    static let mouseFooter =
        "A Magic Mouse scrolls like a trackpad, so Snugbar doesn't change it yet. Quit other apps that change the mouse, or both will reverse it."

    static func title(of use: MouseButtonUse) -> String {
        switch use {
        case .asMac: asMac
        case .back: "Back"
        case .forward: "Forward"
        case .missionControl: missionControl
        case .appWindows: appWindows
        case .showDesktop: showDesktop
        }
    }

    static let keepAwake = "Keep awake"
    static let awakePaneNote = "For long downloads, builds and talks"
    static let awakeUse = "Use Keep awake"
    static let awakeUseNote = "Adds it to the menu bar menu and to the actions for trackpad buttons"
    static let now = "Now"
    static let awakeIdle = "Your Mac sleeps as usual"
    static let awakeStart = "Keep awake"
    static let start = "Start"
    static let awakeTurnOff = "Turn off"
    static let awakeUntilTime = "Until a time"
    static let awakeLength = "Usual length"
    static let awakeLengthNote = "For the button above, the shortcut and trackpad buttons"
    static let awakeScreen = "Keep the screen on"
    static let awakeScreenNote = "When off, the screen may go dark while the Mac keeps working"
    static let awakeBattery = "Stop when the battery is below"
    static let awakeBatteryNote = "Only while the charger isn't connected"
    static let awakeSign = "Dot on the menu bar icon"
    static let awakeSignNote = "Shows that your Mac is being kept awake"
    static let awakeShortcut = "Shortcut to turn it on or off"
    static let minutes15 = "15 minutes"
    static let hour1 = "1 hour"
    static let hours2 = "2 hours"
    static let hours5 = "5 hours"
    static let untilOff = "Until I turn it off"
    static func percent(_ value: Int) -> String { "\(value) %" }

    static func awake(until end: Date?) -> String {
        guard let end else { return "Awake until you turn it off" }
        let time = end.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDateInToday(end) ? "Awake until \(time)" : "Awake until tomorrow, \(time)"
    }

    static func awakeStopped(_ stop: AwakeStop) -> String {
        switch stop {
        case .done: "Keep awake ended"
        case .battery: "Keep awake is off because the battery is low"
        case .heat: "Keep awake is off because your Mac is too hot"
        case .failed: "macOS didn't let Snugbar keep your Mac awake"
        }
    }
}
