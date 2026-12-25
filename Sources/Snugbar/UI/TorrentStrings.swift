import Foundation
import SnugbarCore

extension Strings {
    static let torrents = "Torrents"
    static let torrentsPaneNote = "Load files that many people share with each other"
    static let toolTorrentsNote = "Loads torrents and magnet links, with choice of files and speed limits"
    static let torrentsUse = "Use Torrents"
    static let torrentsUseNote = "Turning it off empties the list. Loaded files stay where they are"
    static let torrentsPaste = "Paste a magnet link"
    static let torrentsAdd = "Add"
    static let torrentsOpenFile = "Open File…"
    static let torrentsEmpty = "No torrents yet"
    static let torrentsEmptyNote = "Paste a magnet link above, or drop a torrent file here."
    static let torrentsUnreadable = "This isn't a magnet link or torrent file that Snugbar can read."
    static let torrentsCrashed = "Loading stopped because of a problem. Your files are safe."
    static let torrentsTryAgain = "Try Again"
    static let torrentsSlow = "Slow speed"
    static let torrentsLegal =
        "While you load, you also share. Everyone who shares can see your internet address."
    static let torrentsStart = "Start"
    static let torrentsNoFiles = "The files are shown after others sent the list."
    static let torrentsPlace = "Save to"
    static let torrentsInOrder = "Load in order"
    static let torrentsInOrderNote = "To watch a film while it loads. A little slower"
    static let torrentsAllFiles = "All files"
    static let torrentsRemove = "Remove from List"
    static let torrentsRemoveFiles = "Move Files to Trash…"
    static let torrentsRemoveNote = "It is taken from the list, and what was loaded goes to the Trash."
    static let torrentsMoveToTrash = "Move to Trash"
    static let torrentsReveal = "Show in Finder"
    static let torrentsCopyLink = "Copy Magnet Link"
    static let torrentsCheck = "Check Files"
    static let torrentsAskAgain = "Look for More People"
    static let torrentsPause = "Pause"
    static let torrentsGoOn = "Continue"
    static let torrentsTrackers = "Trackers"
    static let torrentsPrivate = "Private: only its own trackers are used"
    static let torrentsMore = "More"
    static let torrentsPriority = "Priority"
    static let torrentsSpeed = "Speed"
    static let torrentsDown = "Fastest download"
    static let torrentsUp = "Fastest upload"
    static let torrentsSlowNote = "Uses the two speeds below, for example during a call"
    static let torrentsSlowDown = "Slow download"
    static let torrentsSlowUp = "Slow upload"
    static let torrentsSlowTimes = "Slow at set times"
    static let torrentsAtOnce = "Load at the same time"
    static let torrentsRatio = "Stop sharing after"
    static let torrentsRatioNote = "Compared with the size of the files. 100 % gives back as much as you took"
    static let torrentsOnlyVPN = "Only over a VPN"
    static let torrentsOnlyVPNNote =
        "Without a VPN, everything waits. Names of trackers may still be looked up elsewhere"
    static let torrentsVPNFound = "A VPN is connected"
    static let torrentsVPNMissing = "No VPN is connected"
    static let torrentsDHT = "Find people without a tracker"
    static let torrentsDHTNote =
        "Needed for most magnet links. Uses the public network of other torrent programs"
    static let torrentsStayAwake = "Keep the Mac awake while loading"
    static let torrentsTell = "Say when a torrent is finished"
    static let torrentsOwner = "Magnet links and torrent files"
    static let torrentsOwnerNote = "macOS asks you to confirm"
    static let torrentsOwn = "Open with Snugbar"
    static let torrentsFooter =
        "Load only what you may load. While a torrent is on, others can see your internet address, and you share what you have."

    static func torrentFinished(_ name: String) -> String { "“\(name)” is finished" }
    static func torrentsAskRemove(_ name: String) -> String { "Move the files of “\(name)” to the Trash?" }
    static func torrentsNotTrashed(_ name: String) -> String {
        "The files of “\(name)” couldn't be moved to the Trash. They are still in their folder."
    }
    static func bytes(_ count: Int) -> String {
        Int64(count).formatted(.byteCount(style: .file, spellsOutZero: false))
    }
    static func speed(_ count: Int) -> String { bytes(count) + "/s" }
    static func speedLimit(_ speed: Int) -> String { speed == 0 ? "No limit" : Strings.speed(speed * 1000) }
    static func ratio(_ share: Int) -> String { share == 0 ? "Never" : percent(share) }

    static func title(of priority: FilePriority) -> String {
        switch priority {
        case .skip: "Don't load"
        case .low: "Low"
        case .normal: "Normal"
        case .high: "High"
        }
    }

    static func left(_ seconds: Int) -> String {
        switch seconds {
        case ..<60: "less than a minute left"
        case ..<3600: "\(seconds / 60) min left"
        case ..<86_400: "\(seconds / 3600) h \(seconds % 3600 / 60) min left"
        default: "more than a day left"
        }
    }

    static func people(_ torrent: TorrentState) -> String {
        torrent.peers == 0
            ? "looking for people" : torrent.peers == 1 ? "1 person" : "\(torrent.peers) people"
    }

    /// The small line below the name.
    static func status(of torrent: TorrentState) -> String {
        let amount = "\(bytes(torrent.done)) of \(bytes(torrent.size))"
        switch torrent.status {
        case .findingInfo: return "Getting the list of files, \(people(torrent))"
        case .checking: return "Checking files, \(percent(Int(torrent.checked * 100)))"
        case .waiting: return "Waiting for its turn"
        case .loading:
            return [amount, "↓ \(speed(torrent.down))", torrent.secondsLeft.map(left) ?? people(torrent)]
                .joined(separator: " · ")
        case .sharing:
            return "Sharing · ↑ \(speed(torrent.up)) · gave back \(percent(Int(torrent.ratio * 100)))"
        case .paused: return torrent.size == 0 ? "Paused" : "Paused · \(amount)"
        case .done: return "Finished · \(bytes(torrent.size))"
        case .noVPN: return "Waiting for a VPN"
        case .failed:
            return switch torrent.failure {
            case .noRoom: "Your disk is full"
            case .filesMissing: "Files are missing. Choose Check Files to load them again"
            case .notWritable, nil: "The folder can't be written to"
            }
        }
    }
}
