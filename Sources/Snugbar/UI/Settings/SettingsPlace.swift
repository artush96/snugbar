import Foundation
import Observation
import SnugbarCore

/// One page of the settings window.
enum SettingsPane: String, CaseIterable {
    case layouts, pad, gestures, saving, opening, storage, tools, keepAwake, micMute, watch, mirror, mouse,
        keys, uninstaller, cleaner, stats, background, archives, rules, torrents, notch, dock, general

    enum Group: CaseIterable {
        case trackpad, clipboard, tools, app

        var panes: [SettingsPane] {
            switch self {
            case .trackpad: [.layouts, .pad, .gestures]
            case .clipboard: [.saving, .opening, .storage]
            case .tools: [.tools] + ToolID.allCases.map(SettingsPane.init)
            case .app: [.general]
            }
        }

        /// Tools that are off have no page in the sidebar, unless it is the one on screen.
        func panes(for settings: AppSettings, showing current: SettingsPane) -> [SettingsPane] {
            panes.filter { $0 == current || $0.tool.map(settings.isOn) != false }
        }
    }

    /// The tool this page belongs to.
    var tool: ToolID? { ToolID.allCases.first { SettingsPane($0) == self } }

    init(_ tool: ToolID) {
        self =
            switch tool {
            case .keepAwake: .keepAwake
            case .micMute: .micMute
            case .watch: .watch
            case .mirror: .mirror
            case .mouse: .mouse
            case .keys: .keys
            case .uninstaller: .uninstaller
            case .cleaner: .cleaner
            case .stats: .stats
            case .background: .background
            case .archives: .archives
            case .rules: .rules
            case .torrents: .torrents
            case .notch: .notch
            case .dock: .dock
            }
    }
}

/// The page on screen. Shared, so other windows can open the settings at the right place, and remembered.
@MainActor
@Observable
final class SettingsPlace {
    /// What the panel beside the layout editor changes.
    enum Subject: CaseIterable { case place, layout }

    private static let key = "settingsPane"

    var pane: SettingsPane {
        didSet { defaults?.set(pane.rawValue, forKey: Self.key) }
    }
    var subject = Subject.place
    /// The layout the editor should show next.
    var layoutID: UUID?

    @ObservationIgnored private let defaults: UserDefaults?

    init(_ pane: SettingsPane = .layouts) {
        self.pane = pane
        defaults = nil
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        pane = defaults.string(forKey: Self.key).flatMap(SettingsPane.init) ?? .layouts
    }
}

/// Finds a setting by the words the user sees.
enum SettingsSearch {
    struct Result: Equatable {
        let title: String
        let pane: SettingsPane
    }

    static func results(for text: String) -> [Result] {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return [] }
        return all.filter { result in
            words.allSatisfy {
                result.title.localizedStandardContains($0)
                    || result.pane.title.localizedStandardContains($0)
            }
        }
    }

    static let all: [Result] = SettingsPane.allCases.flatMap { pane in
        titles(on: pane).map { Result(title: $0, pane: pane) }
    }

    private static func titles(on pane: SettingsPane) -> [String] {
        switch pane {
        case .layouts:
            [
                Strings.layoutStyle, Strings.gridSize, Strings.autoTitle, Strings.importLayouts,
                Strings.exportAll, Strings.skipButtons,
            ]
        case .pad:
            [
                Strings.trackpadPad, Strings.holdKeyTitle, Strings.alwaysOn, Strings.startTitle,
                Strings.lookTitle, Strings.positionTitle, Strings.sizeTitle,
            ]
        case .gestures:
            [
                Strings.swipeTitle, Strings.reverse, Strings.loop, Strings.edgesTitle, Strings.leftEdge,
                Strings.rightEdge, Strings.tapFeedback,
            ]
        case .saving:
            [
                Strings.historySave, Strings.historyText, Strings.historyImages, Strings.historyFiles,
                Strings.screenshotsCopy, Strings.historyWords,
            ]
        case .opening:
            [
                Strings.historyKeyTitle, Strings.historyShortcut, Strings.historyReturn,
                Strings.historyPasting, Strings.historyPreview, Strings.clipsTitle,
            ]
        case .storage:
            [
                Strings.historyLimit, Strings.historyAge, Strings.historySpace, Strings.historyExcluded,
                Strings.historyClearsOnQuit, Strings.historyClear,
            ]
        case .tools: [Strings.toolsSearch, Strings.ownIcons]
        case .keepAwake:
            [
                Strings.awakeUse, Strings.awakeLength, Strings.awakeScreen, Strings.awakeBattery,
                Strings.awakeSign, Strings.awakeShortcut, Strings.awakeUntilTime, Strings.awakeRules,
                Strings.awakeUntilDownloaded, Strings.awakeWhileOpen, Strings.awakeDarkWhenLocked,
                Strings.lidUse, Strings.awakeEndsWithSleep, Strings.awakeAtLaunch, Strings.awakeSound,
            ]
        case .micMute:
            [Strings.micUse, Strings.micShortcut, Strings.micHold, Strings.micMessage, Strings.micSign]
        case .watch:
            [Strings.watchUse, Strings.watchMic, Strings.watchCamera, Strings.watchTell, Strings.watchAge]
        case .mirror:
            [
                Strings.mirrorUse, Strings.mirrorShortcut, Strings.mirrorCamera, Strings.mirrorFlip,
                Strings.mirrorShape, Strings.mirrorSize, Strings.mirrorCloses,
            ]
        case .mouse:
            [
                Strings.mouseUse, Strings.mouseReverse, Strings.mouseSideways, Strings.mouseLines,
                Strings.mouseMiddle, Strings.mouseFourth, Strings.mouseFifth, Strings.mouseExcluded,
            ]
        case .keys:
            [
                Strings.keysUse, Strings.keysShortcut, Strings.keysTurnOff, Strings.keysAll,
                Strings.keysClicks, Strings.keysZones, Strings.keysSpot, Strings.keysSize, Strings.keysStay,
                Strings.keysRecordTitle, Strings.keysRecordAll,
            ]
        case .uninstaller:
            [
                Strings.uninstallerUse, Strings.findOrphans, Strings.uninstallerNotice,
                Strings.uninstallerExcluded,
                Strings.findApp,
            ]
        case .cleaner:
            [
                Strings.cleanerUse, Strings.cleanerScan, Strings.cleanerProjects, Strings.cleanerLarge,
                Strings.cleanerOld, Strings.cleanerRemind, Strings.cleanerExcluded,
            ]
        case .stats:
            [
                Strings.statsUse, Strings.statsShown, Strings.statsLook, Strings.statsInterval,
                Strings.statsTellProcessor, Strings.statsTellDisk, Strings.statsTellBattery,
            ]
        case .background:
            [
                Strings.backgroundUse, Strings.backgroundTell, Strings.backgroundTechnical,
                Strings.backgroundApple, Strings.backgroundMore,
            ]
        case .archives:
            [
                Strings.archivesUse, Strings.archivesTypes, Strings.archivesLookFirst, Strings.archivesPlace,
                Strings.archivesFolder, Strings.archivesShow, Strings.archivesTrash,
            ]
        case .rules:
            [
                Strings.rulesUse, Strings.rulesPause, Strings.rulesWait, Strings.rulesAsk,
                Strings.rulesDiaryAge,
            ]
        case .torrents:
            [
                Strings.torrentsUse, Strings.torrentsPlace, Strings.torrentsOwner, Strings.torrentsAtOnce,
                Strings.torrentsRatio, Strings.torrentsStayAwake, Strings.torrentsTell, Strings.torrentsDown,
                Strings.torrentsUp, Strings.torrentsSlow, Strings.torrentsSlowTimes, Strings.torrentsOnlyVPN,
                Strings.torrentsDHT,
            ]
        case .dock:
            [
                Strings.dockUse, Strings.dockHideApple, Strings.dockSide, Strings.dockScreens,
                Strings.dockHiding, Strings.dockSize,
                Strings.dockHover,
                Strings.dockBadges, Strings.dockPreviews, Strings.dockPictures, Strings.dockShowMinimised,
                Strings.dockWidgets, Strings.dockAddTitle, Strings.dockItems,
                Strings.dockReadAgain,
            ]
        case .notch:
            [
                Strings.notchUse, Strings.notchResting, Strings.notchCards, Strings.notchSigns,
                Strings.notchOthers, Strings.notchFullScreen, Strings.notchScreenshots, Strings.notchAge,
            ]
        case .general:
            [
                Strings.openAtLogin, Strings.menuIconTitle, Strings.permission, Strings.version,
                Strings.updateLook, Strings.updateNew, Strings.updateTitle,
            ]
        }
    }
}

extension SettingsPane {
    var title: String {
        switch self {
        case .layouts: Strings.layoutsPane
        case .pad: Strings.padPane
        case .gestures: Strings.gesturesPane
        case .saving: Strings.savingPane
        case .opening: Strings.openingPane
        case .storage: Strings.storagePane
        case .tools: Strings.toolsPane
        case .keepAwake: Strings.keepAwake
        case .micMute: Strings.micMutePane
        case .watch: Strings.watchPane
        case .mirror: Strings.mirror
        case .mouse: Strings.mouse
        case .keys: Strings.showKeys
        case .uninstaller: Strings.uninstaller
        case .cleaner: Strings.cleaner
        case .stats: Strings.stats
        case .background: Strings.background
        case .archives: Strings.archives
        case .rules: Strings.rules
        case .torrents: Strings.torrents
        case .notch: Strings.notch
        case .dock: Strings.dock
        case .general: Strings.generalPane
        }
    }

    var note: String {
        switch self {
        case .layouts: Strings.orderHint
        case .pad: Strings.padPaneNote
        case .gestures: Strings.gesturesPaneNote
        case .saving: Strings.savingPaneNote
        case .opening: Strings.openingPaneNote
        case .storage: Strings.storagePaneNote
        case .tools: Strings.toolsPaneNote
        case .keepAwake: Strings.awakePaneNote
        case .micMute: Strings.micPaneNote
        case .watch: Strings.watchPaneNote
        case .mirror: Strings.mirrorPaneNote
        case .mouse: Strings.mousePaneNote
        case .keys: Strings.keysPaneNote
        case .uninstaller: Strings.uninstallerPaneNote
        case .cleaner: Strings.cleanerPaneNote
        case .stats: Strings.statsPaneNote
        case .background: Strings.backgroundPaneNote
        case .archives: Strings.archivesPaneNote
        case .rules: Strings.rulesPaneNote
        case .torrents: Strings.torrentsPaneNote
        case .notch: Strings.notchPaneNote
        case .dock: Strings.dockPaneNote
        case .general: Strings.generalPaneNote
        }
    }

    var symbol: String {
        switch self {
        case .layouts: "rectangle.grid.3x2"
        case .pad: "command"
        case .gestures: "hand.draw"
        case .saving: "tray.and.arrow.down"
        case .opening: "doc.on.clipboard"
        case .storage: "internaldrive"
        case .tools: "switch.2"
        case .keepAwake: "cup.and.saucer"
        case .micMute: "mic.slash"
        case .watch: "eye"
        case .mirror: "person.crop.square"
        case .mouse: "computermouse"
        case .keys: "keyboard"
        case .uninstaller: "shippingbox"
        case .cleaner: "paintbrush"
        case .stats: "gauge.with.dots.needle.67percent"
        case .background: "bolt.badge.clock"
        case .archives: "doc.zipper"
        case .rules: "folder.badge.gearshape"
        case .torrents: "arrow.down.circle"
        case .notch: "rectangle.topthird.inset.filled"
        case .dock: "dock.rectangle"
        case .general: "gearshape"
        }
    }
}

extension SettingsPane.Group {
    var title: String {
        switch self {
        case .trackpad: Strings.trackpadGroup
        case .clipboard: Strings.historyTitle
        case .tools: Strings.toolsGroup
        case .app: Strings.appGroup
        }
    }
}
