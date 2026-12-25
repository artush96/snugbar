import Foundation
import SnugbarCore

/// The words of the tools that show, find and remove things.
extension Strings {
    static let toolKeysNote = "Shows the keys you press, for people who watch your screen"
    static let toolUninstallerNote = "Removes an app together with its files"
    static let toolCleanerNote = "Finds what fills your disk and says what each thing is"
    static let toolStatsNote = "Processor, memory and network in the menu bar"
    static let toolBackgroundNote = "What starts by itself, from whom, and how to stop it"

    static let stop = "Stop"
    static let all = "All"

    // MARK: The list of tools

    static let tools = "Tools"
    static let backToHistory = "Back to clipboard history"
    static let watchShort = "Mic and camera"
    static let asApps = "Apps"
    static let asList = "List"
    static let toolsOnOff = "Turn tools on or off"
    static let noTools = "No tool is on yet. Turn on the ones you want to use."
    static let muted = "Muted"
    static let recordingKeys = "Recording"
    static func until(_ end: Date) -> String { "Until \(end.formatted(date: .omitted, time: .shortened))" }
    static func inUse(by user: DeviceUser) -> String { "\(title(of: user.device)): \(name(of: user))" }
    static func timeLeft(from now: Date, to end: Date) -> String {
        let minutes = max(Int((end.timeIntervalSince(now) / 60).rounded(.up)), 1)
        let hours = minutes >= 60 ? "\(minutes / 60) h " : ""
        return minutes % 60 == 0 ? "\(hours)left" : "\(hours)\(minutes % 60) min left"
    }
    static let openWindow = "Open window"
    static let keepFiles = "Keep files"
    static let leftoverNote = "Chosen files go to the Trash, so you can put them back."
    static let ownIcons = "Icons of their own in the menu bar"
    static let ownIconsNote =
        "A tool with its own icon is no longer in the menu of the Snugbar icon. Stats always has its own."
    static let watchHistory = "Mic and camera history"
    static func times(of use: DeviceUse, isRunning: Bool) -> String {
        let start = use.start.formatted(date: .omitted, time: .shortened)
        let end = isRunning ? "now" : use.end?.formatted(date: .omitted, time: .shortened)
        let times = end.map { "\(start) to \($0)" } ?? start
        return use.wasAway ? "\(times), while you were away" : times
    }
    static func quitProgram(_ name: String) -> String { "Quit \(name)" }
    static func quitAsk(_ name: String) -> String { "Do you want to quit \(name)?" }
    static let quitNote = "Force quit ends it at once. Work that isn't saved is lost."
    static let forceQuit = "Force quit"
    static func quitFailed(_ name: String) -> String { "macOS didn't let Snugbar quit \(name)" }
    static let look = "Have a look"
    static let looking = "Looking…"
    static let new = "New"
    static let broken = "Doesn't work"
    static let moveToTrash = "Move to Trash"
    static let openTrash = "Open Trash"
    static let showInFinder = "Show in Finder"
    static let chooseFolder = "Choose folder…"
    static let unknownSize = "Size unknown"
    static let nothingFound = "Nothing was found."
    static func bytes(_ count: Int64) -> String { count.formatted(.byteCount(style: .file)) }
    static func items(_ count: Int) -> String { count == 1 ? "1 item" : "\(count) items" }
    static func share(_ value: Double?) -> String { value.map { percent(Int(($0 * 100).rounded())) } ?? "–" }
    static func more(_ name: String) -> String { "More about \(name)" }
    static func andMore(_ count: Int) -> String { "And \(items(count)) more, all smaller" }
    static func showItems(_ count: Int) -> String { "Show \(items(count))" }
    static func hideItems(_ count: Int) -> String { "Hide \(items(count))" }
    static func seconds(_ count: Double) -> String {
        count == 1 ? "1 second" : "\(count.formatted()) seconds"
    }
    static func afterDays(_ count: Int) -> String { "After \(count) days" }
    static func afterMinutes(_ count: Int) -> String {
        count < 60 ? "After \(count) minutes" : count == 60 ? "After 1 hour" : "After \(count / 60) hours"
    }

    static let putBack = "Put back"
    static func putBack(_ title: String) -> String { "Put back \(title)" }
    static let removedTitle = "Moved to the Trash"
    static let removedFooter =
        "Put back works until you empty the Trash. It never replaces a file that is there now."
    static func removedNote(_ group: RemovedGroup) -> String {
        let date = group.date.formatted(date: .abbreviated, time: .shortened)
        let count = items(group.files.count)
        return group.size > 0 ? "\(date), \(count), \(bytes(group.size))" : "\(date), \(count)"
    }
    static func chosenFiles(_ count: Int, _ size: Int64) -> String {
        count == 0 ? "Nothing chosen" : "\(items(count)) chosen, \(bytes(size))"
    }

    // MARK: Show keys

    static let showKeys = "Show keys"
    static let keysPaneNote = "For lessons, talks and screen recordings"
    static let keysUse = "Use Show keys"
    static let keysUseNote = "It reads keys only after you start it, and never starts by itself"
    static let keysShowing = "Your keys are shown"
    static let keysHidden = "Your keys aren't shown"
    static let keysRefused = "macOS didn't let Snugbar see your keys"
    static func keysEnd(_ end: Date) -> String {
        "Turns off at \(end.formatted(date: .omitted, time: .shortened))"
    }
    static let keysShortcut = "Shortcut to start or stop showing"
    static let keysTurnOff = "Turn off by itself"
    static let keysTurnOffNote = "Also when your Mac sleeps or is locked. Counts from the next start"
    static let keysOnScreen = "On the screen"
    static let keysAll = "Show every key"
    static let keysAllNote = "When off, only shortcuts such as ⌘C appear, and never what you type"
    static let keysClicks = "Ring at mouse clicks"
    static let keysZones = "Trackpad buttons"
    static let keysZonesNote = "Shows the name of the button you used on the trackpad pad"
    static let keysSpot = "Place on the main screen"
    static let keysSize = "Key size"
    static let keysStay = "Keys stay for"
    static let keysSecret = "Password field"
    static let keysRecordTitle = "Record keys to a file"
    static let keysRecording = "Your keys are being recorded"
    static let keysNotRecording = "Not recording"
    static let keysNoFolder = "Choose a folder for the file first"
    static let keysRecordStart = "Start recording"
    static let keysStopRecording = "Stop recording keys"
    static let keysRecordAll = "Record every key"
    static let keysRecordAllHint = "When off, only shortcuts are written"
    static let keysShowWhile = "Show keys while recording"
    static let keysRecordAsk = "Record your keys to a file?"
    static let keysRecordNote =
        "Every shortcut you press is written to the file with its time. What you type is not."
    static let keysRecordAllNote =
        "Everything you type is written to the file as plain text. That can include private messages, and passwords in fields that aren't marked as password fields."
    static let keysDeleteAsk = "Delete the file of recorded keys?"
    static let keysDeleteNote = "It doesn't go to the Trash. This can't be undone."
    static let keysNotDeleted = "The file wasn't deleted. Maybe it is already gone, or Snugbar didn't make it"
    static let keysFooter =
        "A red sign stays in the menu bar while keys are shown or recorded. New recordings are added at the end of the same file. Password fields are never shown or recorded."
    static let keysFileStart = "--- Recording started ---"
    static let keysFileEnd = "--- Recording stopped ---"
    static let keysFileSecret = "(password field)"

    static func title(of spot: KeysSettings.Spot) -> String {
        switch spot {
        case .topLeft: "Top left"
        case .top: "Top"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottom: "Bottom"
        case .bottomRight: "Bottom right"
        }
    }

    static func title(of size: KeysSettings.Size) -> String {
        switch size {
        case .small: small
        case .medium: medium
        case .large: large
        }
    }

    static func text(of failure: KeyFile.Failure) -> String {
        switch failure {
        case .notWritable: "Recording is off, because Snugbar can't write to the file"
        case .notOurs: "This folder has another file named \(KeyFile.name). Choose another folder"
        case .full: "Recording is off, because the file is full. Delete or move it to go on"
        }
    }

    // MARK: Uninstaller

    static let uninstaller = "Uninstaller"
    static let uninstallerPaneNote = "When an app goes, its files go too"
    static let uninstallerUse = "Use Uninstaller"
    static let uninstallerUseNote =
        "Turning it off deletes its list of apps and the ways to put files back"
    static let findApp = "Find an app"
    static let uninstallerDrop = "You can also drop an app on this page."
    static let uninstallerDropHere = "You can also drop an app here."
    static let appsInstalled = "Installed"
    static let appsGone = "Deleted earlier"
    static let findOrphans = "Files of apps deleted earlier"
    static let findOrphansNote = "Looks once, when you open the list"
    static let orphansNone = "Nothing found. No deleted app seems to have left files."
    static let orphansLikely = "No longer on this Mac"
    static let orphansMaybe = "Not sure"
    static let orphansMaybeNote =
        "The maker has another app here, or only shared files or a cache are left. Look closely before you choose."
    static func deletedApps(_ count: Int) -> String { count == 1 ? "1 deleted app" : "\(count) deleted apps" }
    static func appsChosen(_ count: Int) -> String { count == 1 ? "1 app chosen" : "\(count) apps chosen" }
    static let chooseAllApps = "Choose all"
    static let chooseNoApps = "Choose none"
    static func chooseAll(_ group: String) -> String { "Choose all: \(group)" }
    static func batchAsk(_ batch: Uninstaller.Batch) -> String {
        batch.files.isEmpty
            ? "No file carries the ID of these apps"
            : "Move files of \(deletedApps(batch.apps.count)) to the Trash?"
    }
    static func batchNote(_ batch: Uninstaller.Batch) -> String {
        guard !batch.files.isEmpty else { return "Open the apps one by one to see what may belong to them." }
        var parts = [
            "\(items(batch.files.count)), \(bytes(batch.size)). Only files with the ID of an app are taken."
        ]
        if batch.hasUnsure {
            parts.append(
                "Some of these apps are in the group Not sure. Apps you still use may need their files.")
        }
        if batch.files.contains(where: \.isSystem) { parts.append("macOS asks for your password.") }
        if batch.needsFullAccess {
            parts.append("Folders in Containers stay until Snugbar has Full Disk Access.")
        }
        parts.append("You can put everything back until you empty the Trash.")
        return parts.joined(separator: " ")
    }
    static let orphansNote = "An app on a disk that isn't connected can appear here too."
    static func filesOf(_ app: String) -> String { "Files of \(app)" }
    static func places(_ places: [LibraryPlace]) -> String {
        "In "
            + places.map { ($0.folder as NSString).lastPathComponent }.formatted(
                .list(type: .and).locale(Locale(identifier: "en")))
    }
    static let lookAtFiles = "Look at files"
    static func lookAtFiles(of app: String) -> String { "Look at files of \(app)" }
    static func installedApps(_ count: Int) -> String { count == 1 ? "1 app" : "\(count) apps" }
    static let uninstallerNotice = "Notice apps deleted in another way"
    static let uninstallerNoticeNote =
        "In Finder, Terminal or by their own uninstaller. It asks right away"
    static let uninstallerExcluded = "Don't ask about these apps"
    static let uninstallerFooter =
        "Nothing is removed before you choose it, and files go to the Trash. Apps of macOS aren't listed. The list of apps stays on this Mac."
    static func appWasRemoved(_ app: String) -> String { "\(app) was removed" }
    static func filesStayed(_ count: Int, _ size: Int64) -> String {
        "\(items(count)) may be left behind, \(bytes(size))."
    }
    static func removeAsk(_ app: String) -> String { "Move files of \(app) to the Trash?" }
    static func removeOldNote(_ count: Int) -> String {
        "\(items(count)). You can put everything back until you empty the Trash."
    }
    static func removeNote(_ count: Int) -> String {
        "\(items(count)). The app quits first. You can put everything back until you empty the Trash."
    }
    static let fullAccessNeeded =
        "macOS lets only apps with Full Disk Access delete folders in Containers. Turn on Snugbar in System Settings and let it reopen. It then offers these files again"
    static let systemFiles = "Needs your password"
    static let systemFilesNote =
        "Finder moves these to the Trash, and macOS asks for your password. Snugbar never sees it."

    static func title(of certainty: Leftover.Certainty) -> String {
        switch certainty {
        case .sure: "Belongs to this app"
        case .probable: "Probably belongs to it"
        case .shared: "Also used by other apps"
        }
    }

    static func note(of certainty: Leftover.Certainty) -> String {
        switch certainty {
        case .sure: "These carry the ID of the app."
        case .probable: "Only the name fits. Look inside before you choose them."
        case .shared: "Removing these can break the other apps."
        }
    }

    static func why(_ file: LeftoverFile) -> String {
        let place = ((file.id as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
        let reason =
            switch file.reason {
            case nil: "The app"
            case .itsID: "Has its ID"
            case .itsPart: "Has the ID of one of its parts"
            case .itsGroup: "Named in the app's signature"
            case .itsName: "Has its name"
            case .maker: "Has the name of its maker"
            }
        return "\(reason), in \(place)"
    }

    static func text(of outcome: Uninstaller.Outcome) -> String {
        switch outcome {
        case .removed(let count, let size): "\(items(count)) moved to the Trash, \(bytes(size))"
        case .stillRunning(let app): "\(app) is still open. Quit it and try again. Nothing was moved"
        case .stayed(let paths):
            "\(items(paths.count)) couldn't be moved: "
                + paths.prefix(3).map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
                + ". Try again and allow it when macOS asks"
        case .needsFullAccess(let paths):
            "\(items(paths.count)) stayed. \(fullAccessNeeded)"
        case .needsFinder(let paths):
            "\(items(paths.count)) stayed, because macOS protects them. Let Snugbar use Finder to move them: in System Settings, open Automation and turn on Finder under Snugbar. Then try again"
        case .notAllBack: notAllBack
        }
    }
    static let notAllBack =
        "Not everything could be put back. The Trash was emptied, a new file is in its place, or macOS protects the folder. In the Trash, right-click the file and choose Put Back"

    // MARK: Cleaner

    static let cleaner = "Cleaner"
    static let cleanerPaneNote = "What can go, and what does it cost you"
    static let cleanerUse = "Use Cleaner"
    static let cleanerUseNote = "Turning it off deletes the ways to put files back"
    static let cleanerScan = "Look for files"
    static let cleanerScanAgain = "Look again"
    static let cleanerFailed = "Looking ended too early, so this list isn't complete"
    static let cleanerNothing = "Nothing worth removing was found."
    static let cleanerTrashNote = "The space is free after you empty the Trash"
    static func freeSpace(_ size: Int64) -> String { "\(bytes(size)) free" }
    static func cleanerFound(_ size: Int64) -> String { "\(bytes(size)) found" }
    static func cleanTitle(_ count: Int) -> String { "Cleaner, \(items(count))" }
    static func cleanAsk(_ count: Int, _ size: Int64) -> String {
        "Move \(items(count)) to the Trash, \(bytes(size))?"
    }
    static let cleanNote = "You can put everything back until you empty the Trash."
    static let cleanCareful =
        "Some of these can exist nowhere else, such as your own large files, backups or app archives. Look at them once more."
    static let cleanInUse = "Its app is open. Quit it first"
    static func changed(_ date: Date, in place: String) -> String {
        date == .distantPast
            ? "In \(place)" : "Changed \(date.formatted(date: .abbreviated, time: .omitted)), in \(place)"
    }
    static let cleanerProjects = "Project folders"
    static let cleanerProjectsNote = "In your home folder. Snugbar looks for build folders only here"
    static let cleanerLarge = "A file is large from"
    static let cleanerOld = "A download is old"
    static let cleanerOwnNote = "macOS asks for each of your folders the first time."
    static let cleanerRemind = "Remind me when less is free"
    static let cleanerRemindNote = "Looks once an hour. It never cleans by itself"
    static let cleanerExcluded = "Never touch these folders"
    static let cleanerFooter =
        "Files that exist only in iCloud aren't downloaded. Caches of macOS itself stay."
    static let diskLow = "Your disk is getting full"
    static func onlyFree(_ size: Int64) -> String { "Only \(bytes(size)) free. See what can go." }

    static func title(of group: CleanKind.Group) -> String {
        switch group {
        case .apps: "Apps"
        case .developer: "Developer tools"
        case .ownFiles: "Your own files"
        }
    }
    static func lookFor(_ group: CleanKind.Group) -> String { "Look for: \(title(of: group).lowercased())" }

    static func title(of kind: CleanKind) -> String {
        switch kind {
        case .appCaches: "App caches"
        case .browserCaches: "Browser caches"
        case .logs: "Logs"
        case .crashReports: "Crash reports"
        case .xcodeBuilds: "Xcode builds"
        case .deviceSupport: "Xcode device support"
        case .simulatorCaches: "Simulator caches"
        case .packageCaches: "Package downloads"
        case .projectBuilds: "Project builds"
        case .models: "AI models"
        case .xcodeArchives: "Xcode archives"
        case .oldDownloads: "Old downloads"
        case .largeFiles: "Large files"
        case .deviceBackups: "iPhone and iPad backups"
        }
    }

    static func note(of kind: CleanKind) -> String {
        switch kind {
        case .appCaches: "Copies that apps make again. They may start slower once"
        case .browserCaches: "Websites load slower once. Logins and history stay"
        case .logs: "Notes that apps write about their work"
        case .crashReports: "Only useful to find out why an app crashed"
        case .xcodeBuilds: "Xcode builds slower once"
        case .deviceSupport: "Made again when you connect a device with that version"
        case .simulatorCaches: "Simulators start slower once"
        case .packageCaches: "Downloaded again when a project needs them"
        case .projectBuilds: "Install and build again before you work on that project"
        case .models: "Large downloads. You need to download them again"
        case .xcodeArchives: "Needed to read crash reports of apps you released"
        case .oldDownloads: "Not opened or changed for a long time"
        case .largeFiles: "Your own files. Only you know if you need them"
        case .deviceBackups: "Maybe the only copy of a device"
        }
    }

    static func text(of outcome: Cleaner.Outcome) -> String {
        switch outcome {
        case .moved(let size): "\(bytes(size)) moved to the Trash"
        case .stayed(let count): "\(items(count)) couldn't be moved. macOS protects them, or they changed"
        case .notAllBack: notAllBack
        }
    }

    // MARK: Stats

    static let stats = "Stats"
    static let statsPaneNote = "See at a glance why your Mac is slow"
    static let statsUse = "Use Stats"
    static let statsUseNote = "Adds numbers to the menu bar. Click them for the last minutes"
    static let statsNothing = "Nothing is shown in the menu bar"
    static let statsShown = "In the menu bar"
    static let statsLook = "Show as"
    static let statsInterval = "Update every"
    static let statsIntervalNote = "At least 5 seconds on battery, to save energy"
    static let statsAlerts = "Tell me when"
    static let statsTellProcessor = "The processor is over 90 % for 5 minutes"
    static let statsTellDisk = "Less than 10 GB is free"
    static let statsTellBattery = "The battery is charged to 80 %"
    static let statsFooter =
        "Nothing is saved. Reading stops while the screen is off. Temperatures and fans aren't shown."
    static let statProcessor = "Processor"
    static let statMemory = "Memory"
    static let statNetwork = "Network"
    static let statDisk = "Free space"
    static let statBattery = "Battery"
    static let statBusiest = "Busiest programs"
    static let statWait = "Measuring…"
    static func speeds(received: Double, sent: Double) -> String {
        "↓ \(ShortNumber.speed(received))B/s  ↑ \(ShortNumber.speed(sent))B/s"
    }

    static func title(of look: StatsSettings.Look) -> String {
        switch look {
        case .number: "Numbers"
        case .graph: "Graphs"
        case .both: "Both"
        }
    }

    static func text(of alert: StatsAlert) -> String {
        switch alert {
        case .processor: "Your processor has been very busy for 5 minutes"
        case .disk: "Less than 10 GB is free on your disk"
        case .battery: "Your battery is charged to 80 %"
        }
    }

    // MARK: Background items

    static let background = "Background items"
    static let backgroundPaneNote = "What starts by itself on your Mac"
    static let backgroundUse = "Use Background items"
    static let backgroundUseNote = "Turning it off changes nothing about the items themselves"
    static let backgroundNone = "Nothing starts by itself."
    static func backgroundList(_ count: Int) -> String { items(count) }
    static let backgroundListNote =
        "Turning an item off can stop updates or a part of its app. Items without a switch belong to the whole Mac and need your password, so Snugbar only shows them."
    static let backgroundTell = "Tell me about new items"
    static let backgroundTellNote = "When an app adds something that starts by itself"
    static let backgroundTechnical = "Show technical names"
    static let backgroundApple = "Show items of macOS"
    static let backgroundMore = "Items of newer apps"
    static let backgroundMoreNote = "macOS keeps those in System Settings, where only you can change them"
    static func backgroundRemoveAsk(_ name: String) -> String { "Move \(name) to the Trash?" }
    static let backgroundRemoveNote =
        "It does nothing any more. You can put it back until you empty the Trash."
    static func newBackground(_ names: [String]) -> String {
        names.count == 1
            ? "\(names[0]) now starts by itself" : "\(names.count) new items start by themselves"
    }
    static let newBackgroundNote = "It was just added to your Mac. You can turn it off."
    static func homebrew(_ name: String) -> String { "\(name) (Homebrew)" }
    static func showLog(_ name: String) -> String { "Show log \(name)" }

    static func text(of status: JobStatus) -> String {
        switch status {
        case .damaged: "Its file is empty or damaged"
        case .programMissing: "Its program is gone"
        case .failing(let code): "Stopped with error \(code)"
        case .running: "Running"
        case .waiting: "Waiting"
        case .off: "Off"
        case .unknown: "State unknown"
        }
    }

    static func when(_ item: BackgroundItem) -> String {
        let owner =
            switch item.place {
            case .user: "only for you"
            case .everyone: "for every user"
            case .system: "for the whole Mac"
            }
        guard let job = item.job else { return owner }
        let time =
            job.staysRunning
            ? "always on"
            : job.seconds.map(interval)
                ?? (job.isTimed ? "at set times" : job.startsAtLogin ? "at login" : "when needed")
        return "\(time), \(owner)"
    }

    private static func interval(_ seconds: Int) -> String {
        "every "
            + Duration.seconds(seconds).formatted(
                .units(allowed: [.days, .hours, .minutes, .seconds], width: .wide, maximumUnitCount: 1))
    }

    static func text(of problem: BackgroundItems.Problem) -> String {
        switch problem {
        case .notSwitched(let name): "macOS didn't change \(name)"
        case .notRemoved(let name): "\(name) couldn't be moved to the Trash"
        case .notAllBack: notAllBack
        }
    }
}
