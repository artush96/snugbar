import Foundation
import SnugbarCore

extension Strings {
    // MARK: Archives

    static let archives = "Archives"
    static let toolArchivesNote = "Unpacks zip, rar, 7z and other archives, and makes zip files"
    static let archivesPaneNote = "Double-click an archive and get a folder"
    static let archivesUse = "Use Archives"
    static let archivesUseNote = "Turning it off gives file types back to the apps that opened them before"
    static let archivesTypes = "Open with Snugbar"
    static let archivesTypesNote = "A double-click in the Finder then unpacks the file"
    static let archivesTypeRefused = "macOS didn't change which app opens these files."
    static let archivesLookFirst = "Look inside first"
    static let archivesLookFirstNote = "A double-click opens the list instead of unpacking at once"
    static let archivesPlace = "Unpack to"
    static let archivesSame = "The same folder"
    static let archivesFolder = "Always make a folder"
    static let archivesFolderNote = "Otherwise only when there is more than one thing inside"
    static let archivesShow = "Show the result in the Finder"
    static let archivesTrash = "Move the archive to the Trash afterwards"
    static let archivesTrashNote = "Only when everything was unpacked"
    static let archivesFooter =
        "Unpacked files keep the mark of a download, so macOS still checks apps from the internet. 7z and rar files with a password can't be opened yet."
    static let archiveDrop = "Drop an archive here to unpack it, or files to pack them"
    static let archiveChoose = "Open archive…"
    static let archivePack = "Pack files…"
    static let archivePackAsk = "Pack as"
    static let archiveZip = "Zip"
    static let archiveTar = "tar.gz"
    static let archiveUnpack = "Unpack"
    static let archiveUnpackChosen = "Unpack chosen"
    static let archiveReading = "Looking inside…"
    static let archiveWorking = "Working…"
    static let archiveDone = "Done"
    static let archivePartly = "Some parts were damaged or not allowed. The rest is here."
    static let archiveKept = "The archive couldn't be moved to the Trash."
    static let archiveNext = "Next archive"
    static let archiveAnother = "Another archive"
    static let archivePassword = "Password"
    static let archiveNames = "Names are written in"
    static let archiveTryAgain = "Try again"
    static let archiveAnyway = "Unpack anyway"
    static let archiveFind = "Find in this archive"
    static func archiveSummary(_ count: Int, _ size: Int64) -> String {
        size > 0 ? "\(items(count)), \(bytes(size))" : items(count)
    }

    static func title(of type: ArchiveType) -> String {
        switch type {
        case .zip: "Zip"
        case .sevenZip: "7z"
        case .rar: "Rar"
        case .tar: "Tar, gz, bz2 and xz"
        case .other: "Cab, cpio, lha and xar"
        }
    }

    static func title(of encoding: NameEncoding) -> String {
        switch encoding {
        case .automatic: "Automatic"
        case .cyrillicDOS: "Cyrillic (DOS)"
        case .cyrillicWindows: "Cyrillic (Windows)"
        case .western: "Western European"
        case .japanese: "Japanese"
        case .chinese: "Chinese"
        case .korean: "Korean"
        }
    }

    static func text(of failure: ArchiveFailure) -> String {
        switch failure {
        case .notReadable: "This file is damaged, or it isn't an archive that Snugbar can open."
        case .needsPassword(let isWrong):
            isWrong ? "That password is wrong." : "This archive needs a password."
        case .lockNotSupported:
            "This archive is locked with a password in a way that Snugbar can't open yet."
        case .oddNames: "The names inside are in an old encoding. Choose one until they look right."
        case .tooLarge(let size):
            size == .max
                ? "This archive says it is endless. It may be made to fill your disk."
                : "This would take \(bytes(size)), far more than the archive itself. Some archives are made to fill a disk."
        case .noRoom: "There isn't enough room on the disk."
        case .notWritable: "Snugbar can't save in this folder. Choose another one in the settings."
        case .stopped: ""
        }
    }

    // MARK: Folder rules

    static let rules = "Folder rules"
    static let toolRulesNote = "Sorts, renames and tidies files in folders by your rules"
    static let rulesPaneNote = "Folders that tidy themselves"
    static let rulesUse = "Use Folder rules"
    static let rulesUseNote = "Looks only when something changes in a folder with rules"
    static let rulesPause = "Pause all rules"
    static let rulesWait = "Wait after the last change"
    static let rulesWaitNote = "So a file that is still being saved is left alone"
    static let rulesAsk = "Stop and ask from"
    static let rulesAskNote = "When a rule wants to take more files at once"
    static let rulesDiaryAge = "Keep the diary for"
    static let rulesFooter =
        "Rules look at what lies directly in the folder, not deeper. They never replace a file, and delete only by moving to the Trash."
    static let rulesTab = "Rules"
    static let diaryTab = "Diary"
    static let rulesNoFolders =
        "Choose a folder, such as Downloads, and say what should happen with its files."
    static let rulesFolderRefused = "Rules can't be used for this folder."
    static let rulesFolderClosed =
        "macOS doesn't let Snugbar read this folder. Allow it in System Settings, Privacy & Security, Files and Folders."
    static let ruleAdd = "Add rule"
    static let ruleEmpty = "Empty rule"
    static let ruleNew = "New rule"
    static let ruleEdit = "Edit"
    static let ruleNeeds = "When"
    static let ruleAll = "All of these fit"
    static let ruleAny = "One of these fits"
    static let ruleThen = "Then"
    static let ruleAddCondition = "Add condition"
    static let ruleAddAction = "Add action"
    static let ruleSaveOn = "Save and turn on"
    static let ruleTurnOn = "Turn on"
    static let ruleNothingNow = "No file fits now."
    static let ruleDays = "days"
    static let ruleMegabytes = "MB"
    static func ruleMore(_ count: Int) -> String { "And \(files(count)) more" }
    static func undoAll(_ count: Int) -> String { "Undo all \(count)" }
    static let ruleTextHint = "Words, with commas between"
    static let ruleNamePattern = "{date} {name}"
    static let ruleNameHint = "{name} is the old name, {date} the day it arrived"
    static let ruleChooseShortcut = "Choose a shortcut"
    static let ruleAllow = "Do it"
    static let waitingForYou = "Waits for you"
    static let ruleHeldNote = "Nothing was changed yet."
    static let diaryEmpty = "Nothing has been done yet."
    static let diaryUndone = "Undone"
    static func forDays(_ count: Int) -> String { "\(count) days" }
    static func minutes(_ count: Int) -> String {
        count == 60 ? "1 hour" : count == 1 ? "1 minute" : "\(count) minutes"
    }
    static func files(_ count: Int) -> String { count == 1 ? "1 file" : "\(count) files" }
    static func ruleTakes(_ count: Int) -> String { "Takes \(files(count)) now" }
    static func ruleHeld(_ held: FolderRules.Held) -> String {
        "\(held.rule) wants to take \(files(held.count))"
    }
    static func turnOn(_ rule: String) -> String { "Turn on \(rule)?" }
    static func diaryStayed(_ count: Int) -> String {
        "\(files(count)) couldn't go back completely. Something else has its name or changed it."
    }

    static let readyMade: [FileRule] = [
        FileRule(
            name: "Old installers to the Trash",
            conditions: [
                RuleCondition(.kind, kind: .installer), RuleCondition(.added, number: 30),
            ], actions: [RuleAction(.trash)]),
        FileRule(
            name: "Screenshots to a folder", conditions: [RuleCondition(.name, text: "Screenshot")],
            actions: [RuleAction(.move)]),
        FileRule(
            name: "Pictures by month", conditions: [RuleCondition(.kind, kind: .image)],
            actions: [RuleAction(.sortByMonth)]),
        FileRule(
            name: "Unpack archives", conditions: [RuleCondition(.kind, kind: .archive)],
            actions: [RuleAction(.unpack), RuleAction(.trash)]),
    ]

    static func title(of kind: FileKind) -> String {
        switch kind {
        case .folder: "Folder"
        case .image: "Picture"
        case .video: "Video"
        case .audio: "Sound"
        case .document: "Document"
        case .archive: "Archive"
        case .installer: "Installer"
        case .app: "App"
        case .other: "Other"
        }
    }

    static func folderName(of kind: FileKind) -> String {
        switch kind {
        case .folder: "Folders"
        case .image: "Pictures"
        case .video: "Videos"
        case .audio: "Sounds"
        case .document: "Documents"
        case .archive: "Archives"
        case .installer: "Installers"
        case .app: "Apps"
        case .other: "Other files"
        }
    }

    static func title(of subject: RuleCondition.Subject) -> String {
        switch subject {
        case .name: "Name contains"
        case .ending: "Name ends with"
        case .kind: "Kind is"
        case .largerThan: "Larger than"
        case .smallerThan: "Smaller than"
        case .added: "Added at least … ago"
        case .changed: "Changed at least … ago"
        case .opened: "Opened at least … ago"
        case .source: "Downloaded from"
        case .tag: "Has the tag"
        case .words: "Text inside contains"
        }
    }

    static func title(of verb: RuleAction.Verb) -> String {
        switch verb {
        case .move: "Move to"
        case .copy: "Copy to"
        case .sortByMonth: "Put in a folder by month"
        case .sortByKind: "Put in a folder by kind"
        case .rename: "Rename to"
        case .tag: "Add the tag"
        case .unpack: "Unpack"
        case .trash: "Move to Trash"
        case .shortcut: "Run Apple Shortcut"
        case .tell: "Tell me"
        }
    }

    static func text(of problem: RulePlaces.Problem) -> String {
        switch problem {
        case .notComplete:
            "Fill in every line. A rename needs {name}, and nothing can come after the Trash."
        case .folderNotAllowed: "Files can't be moved to this folder."
        case .sameFolder: "The file is already in this folder. Choose another one."
        case .loop: "Another rule brings these files back here. They would go round in circles."
        }
    }

    static func text(of failure: RuleFailure) -> String {
        switch failure {
        case .folderMissing: "The folder isn't there"
        case .notAllowed: "macOS didn't allow it"
        case .gone: "The file was gone"
        case .notTrashed: "It couldn't be moved to the Trash"
        case .archive: "It couldn't be unpacked"
        case .shortcut: "The shortcut failed"
        case .other: "It didn't work"
        }
    }

    static func text(of step: RuleStep) -> String {
        let place = ((step.to as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
        let name = (step.to as NSString).lastPathComponent
        switch step.kind {
        case .moved:
            return (step.from as NSString).deletingLastPathComponent
                == (step.to as NSString).deletingLastPathComponent ? "now \(name)" : "moved to \(place)"
        case .copied: return "copied to \(place)"
        case .tagged: return "tag \(step.to)"
        case .unpacked: return "unpacked as \(name)"
        case .trashed: return "moved to the Trash"
        case .ran: return "shortcut ran"
        case .told: return "told you"
        }
    }

    static func diaryNote(_ entry: DiaryEntry) -> String {
        if entry.isUndone { return diaryUndone }
        let parts = entry.steps.map(text) + (entry.failure.map { [text(of: $0)] } ?? [])
        return parts.isEmpty ? "Nothing to do" : parts.joined(separator: ", ")
    }

    // MARK: Notch

    static let notch = "Notch"
    static let toolNotchNote = "Keeps files, copies and a timer in the space around the camera"
    static let notchPaneNote = "Rest the pointer on the notch, or hold a file over it"
    static let notchUse = "Use Notch"
    static let notchUseNote = "Closed, it does nothing until the pointer comes"
    static let notchNoPlace =
        "None of your screens has a notch now. You can show a small pill on them instead."
    static let notchResting = "Open when the pointer rests on it"
    static let notchRestingNote = "Otherwise with a click"
    static let notchCards = "Cards"
    static let notchCardsNote = "The first one opens at the start. Use the arrows to change the order."
    static let notchSigns = "Beside the closed notch"
    static let notchSignsNote = "Each shows only while it is true. Clicks go through to the menu bar."
    static let notchOthers = "Show a small pill on screens without a notch"
    static let notchFullScreen = "Hide while an app fills the screen"
    static let notchScreenshots = "Hide in screenshots and recordings"
    static let notchAge = "Empty the shelf after"
    static let notchFooter =
        "The shelf keeps links. Your files stay where they are. The calendar is read only while its card is open."
    static let shelfEmpty = "Drop files here and pick them up later"
    static let shelfDrop = "Let go to keep it here"
    static let shelfClear = "Clear"
    static let shelfGone = "This file was moved or deleted"
    static let airDrop = "AirDrop"
    static func removeFromShelf(_ name: String) -> String { "Take \(name) off the shelf" }
    static let notchNoCopies = "Nothing was copied yet"
    static let notchHistoryOff = "Turn on the clipboard history to see your last copies"
    static let notchNoControls = "Turn on Keep awake, Mic mute or Mirror to have them here"
    static let notchNoStats = "Turn on Stats to see its numbers here"
    static let notchMicrophone = "Microphone"
    static let timerPause = "Pause"
    static let timerResume = "Go on"
    static let timerDone = "Time is up"
    static let calendarNote =
        "Shows your next meeting with a button to join. Snugbar saves nothing from your calendar."
    static let calendarAllow = "Allow calendar…"
    static let calendarRefused = "Allow the calendar in System Settings, Privacy & Security, Calendars"
    static let meetingNone = "No meeting in the next 24 hours"
    static let meetingJoin = "Join"

    static func clock(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds.rounded()).formatted(
            .time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
    static func minutesLeft(_ seconds: TimeInterval) -> String {
        "\(max(Int((seconds / 60).rounded(.up)), 1)) min"
    }
    static func shelfAge(_ hours: Int) -> String {
        switch hours {
        case 0: never
        case 1: "1 hour"
        case ..<24: "\(hours) hours"
        case 24: "1 day"
        default: "\(hours / 24) days"
        }
    }

    static func title(of card: NotchCard) -> String {
        switch card {
        case .shelf: "Shelf"
        case .copies: "Last copies"
        case .timer: "Timer"
        case .controls: "Switches"
        case .stats: stats
        case .meeting: "Next meeting"
        }
    }

    static func title(of sign: NotchSign) -> String {
        switch sign {
        case .timer: "Time left"
        case .muted: "Microphone is muted"
        case .awake: "Mac is kept awake"
        case .recording: "Microphone, camera or keys are in use"
        case .charging: "Battery is charging"
        }
    }
}
