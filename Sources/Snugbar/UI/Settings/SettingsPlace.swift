import Foundation
import Observation

/// One page of the settings window.
enum SettingsPane: String, CaseIterable {
    case layouts, pad, gestures, saving, opening, storage, general

    enum Group: CaseIterable {
        case trackpad, clipboard, app

        var panes: [SettingsPane] {
            switch self {
            case .trackpad: [.layouts, .pad, .gestures]
            case .clipboard: [.saving, .opening, .storage]
            case .app: [.general]
            }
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
                Strings.positionTitle, Strings.sizeTitle,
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
        case .general:
            [Strings.openAtLogin, Strings.menuIconTitle, Strings.permission, Strings.version]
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
        case .general: "gearshape"
        }
    }
}

extension SettingsPane.Group {
    var title: String {
        switch self {
        case .trackpad: Strings.trackpadGroup
        case .clipboard: Strings.historyTitle
        case .app: Strings.appGroup
        }
    }
}
