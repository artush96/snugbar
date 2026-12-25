import SnugbarCore
import SwiftUI

/// Colours, sizes and type from the approved mockup. Components use these and nothing else.
enum Theme {
    enum Palette {
        static let accent = Color(red: 0.835, green: 0.949, blue: 0.290)
        static let pad = Color(red: 0.125, green: 0.137, blue: 0.153)
        static let zone = Color(red: 0.204, green: 0.224, blue: 0.251)
        static let zoneRaised = Color(red: 0.322, green: 0.349, blue: 0.380)
        static let trackpadArea = Color(red: 0.161, green: 0.176, blue: 0.200)
        static let sliderFill = Color(red: 0.451, green: 0.482, blue: 0.522)
        static let edge = Color(red: 0.290, green: 0.310, blue: 0.337)
        static let ink = Color(red: 0.086, green: 0.094, blue: 0.106)
        static let onPad = Color(red: 0.953, green: 0.957, blue: 0.961)
        static let onPadMuted = Color(red: 0.765, green: 0.784, blue: 0.808)
        // Windows follow light and dark mode. `ink` and the pad's colours never change.
        static let onWindow = adaptive(0x16181B, dark: 0xF3F4F5)
        static let onWindowMuted = adaptive(0x4A5058, dark: 0xB9BEC7)
        static let window = adaptive(0xFFFFFF, dark: 0x1E2126)
        /// Over the blurred desktop, so text stays readable on any wallpaper.
        static let windowTint = adaptive(0xF3F5F8, dark: 0x1E2126).opacity(0.8)
        static let field = adaptive(0xFFFFFF, dark: 0x2B2F35)
        static let fieldEdge = adaptive(0x8D939B, dark: 0x7D838C)
        static let sidebar = adaptive(0xF5F5F6, dark: 0x25282D)
        static let trackpad = adaptive(0xC9CCD0, dark: 0x4A4F57)
        static let zoneOnWindow = adaptive(0xF7F8F9, dark: 0x2B2F35)
        static let warning = adaptive(0xFFE9C4, dark: 0x5A4216)
        /// A chosen option or the main button.
        static let emphasis = adaptive(0x16181B, dark: 0xD5F24A)
        static let onEmphasis = adaptive(0xF3F4F5, dark: 0x16181B)
        /// A switch that is on. Its white knob needs a darker green than `accent`.
        static let switchOn = adaptive(0x16181B, dark: 0x6F8A12)
        /// The track behind side-by-side choices, and the raised part on the chosen one.
        static let control = Color.primary.opacity(0.09)
        static let segment = adaptive(0xFFFFFF, dark: 0xD5F24A)
        static let onSegment = ink
        static let granted = adaptive(0x1D7A34, dark: 0x8BE28F)
        static let desktop = adaptive(0x3F8CC4, dark: 0x1F5D78)
        static let finger = Color(red: 0.851, green: 0.553, blue: 0.424)
        static let fingernail = Color(red: 0.965, green: 0.804, blue: 0.714)
        /// Behind text on glass, so it stays readable over any wallpaper. Follows light and dark mode.
        static let glassTint = Color(nsColor: .windowBackgroundColor).opacity(0.35)
        /// On the glass of the preview. That window never has the keyboard, so macOS shows its glass grey and dull, and
        /// it lies over the text of the list.
        static let previewVeil = Color(
            nsColor: NSColor(name: nil) {
                $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                    ? NSColor(white: 0.1, alpha: 0.5) : NSColor(white: 1, alpha: 0.62)
            })
        /// As black as the dead space of the screen.
        static let notch = Color.black
        static let badge = Color(red: 0.902, green: 0.180, blue: 0.165)
        static let recording = Color(red: 1, green: 0.412, blue: 0.380)
        static let glassSolid = Color(nsColor: .windowBackgroundColor)
        static let glassSelection = Color.primary.opacity(0.14)
        static let glassHover = Color.primary.opacity(0.07)
        static let glassMuted = Color.primary.opacity(0.8)

        /// Behind the white picture of a tool.
        static func badge(of tool: ToolID) -> Color {
            switch tool {
            case .keepAwake: Color(red: 0.541, green: 0.353, blue: 0.169)
            case .micMute: Color(red: 0.659, green: 0.227, blue: 0.227)
            case .watch: Color(red: 0.184, green: 0.435, blue: 0.659)
            case .mirror: Color(red: 0.357, green: 0.310, blue: 0.639)
            case .mouse: Color(red: 0.357, green: 0.373, blue: 0.408)
            case .keys: Color(red: 0.290, green: 0.333, blue: 0.376)
            case .uninstaller: Color(red: 0.541, green: 0.416, blue: 0.122)
            case .cleaner: Color(red: 0.173, green: 0.478, blue: 0.353)
            case .stats: Color(red: 0.310, green: 0.478, blue: 0.071)
            case .background: Color(red: 0.659, green: 0.329, blue: 0.122)
            case .archives: Color(red: 0.455, green: 0.333, blue: 0.243)
            case .rules: Color(red: 0.157, green: 0.447, blue: 0.525)
            case .torrents: Color(red: 0.129, green: 0.424, blue: 0.443)
            case .dock: Color(red: 0.208, green: 0.353, blue: 0.565)
            case .notch: Color(red: 0.180, green: 0.188, blue: 0.208)
            }
        }

        private static func adaptive(_ light: Int, dark: Int) -> Color {
            Color(
                nsColor: NSColor(name: nil) { appearance in
                    let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                    let value = isDark ? dark : light
                    return NSColor(
                        srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255,
                        blue: CGFloat(value & 0xFF) / 255, alpha: 1)
                })
        }
    }

    enum Space {
        static let small: CGFloat = 8
        static let medium: CGFloat = 12
        static let large: CGFloat = 20
        static let extraLarge: CGFloat = 32
    }

    enum Radius {
        static let control: CGFloat = 12
        static let zone: CGFloat = 15
        static let pad: CGFloat = 28
        static let notch: CGFloat = 10
        static let panel: CGFloat = 18
        static let history: CGFloat = 32
        static let preview: CGFloat = 22
        static let historyRow: CGFloat = 24
        static let historyPicture: CGFloat = 6
    }

    enum Size {
        /// The pad keeps the built-in trackpad's proportions, about 143 by 85 mm.
        static let pad = CGSize(width: 640, height: 381)
        /// The pad when it shows only the button in use.
        static let touched = CGSize(width: 200, height: 136)
        static let padHeader: CGFloat = 34
        static let edgeBar = CGSize(width: 4, height: 180)
        static let edgeBadge: CGFloat = 64
        static let padPointerGap: CGFloat = 28
        static let dot: CGFloat = 7
        /// A copy's picture on a button.
        static let padPicture = CGSize(width: 66, height: 48)
        static let cancelRing: CGFloat = 52
        /// Room for the edge sliders beside the middle of a grid.
        static let cancelInset = CGSize(width: 110, height: 60)
        static let padBottomMargin: CGFloat = 56
        static let shadowRoom: CGFloat = 40
        static let permissionWidth: CGFloat = 640
        static let permissionPicture: CGFloat = 180
        static let settingsWindow = CGSize(width: 1160, height: 740)
        static let settingsMinimum = CGSize(width: 1060, height: 620)
        static let sidebar: CGFloat = 226
        static let sidebarRow: CGFloat = 34
        static let segment: CGFloat = 28
        static let undoHeight: CGFloat = 36
        /// Between a floating panel and the edge of the window.
        static let panelMargin: CGFloat = 10
        /// Room for the window's three buttons.
        static let titleBar: CGFloat = 40
        static let inspector: CGFloat = 300
        static let editorRow: CGFloat = 118
        static let controlsEditor: CGFloat = 440
        static let formWidth: CGFloat = 680
        static let shortcutField: CGFloat = 220
        static let limitField: CGFloat = 90
        static let layoutPicture = CGSize(width: 76, height: 46)
        static let layoutTile: CGFloat = 122
        /// The small pictures at the top of a page.
        static let preview: CGFloat = 130
        static let picker = CGSize(width: 420, height: 520)
        static let stepPicker = CGSize(width: 420, height: 640)
        static let rowIcon: CGFloat = 28
        static let rowTitle: CGFloat = 90
        static let smallIcon: CGFloat = 18

        static func mirror(_ size: MirrorSettings.Size, _ shape: MirrorSettings.Shape) -> CGSize {
            let height: CGFloat =
                switch size {
                case .small: 200
                case .medium: 300
                case .large: 420
                }
            return CGSize(width: shape == .circle ? height : height * 4 / 3, height: height)
        }

        /// For using one tool.
        static let toolWindow = CGSize(width: 480, height: 560)
        static let smallToolWindow = CGSize(width: 380, height: 300)
        static let menuIcon: CGFloat = 16
        static let dayButton: CGFloat = 26
        static let statsWindow = CGSize(width: 380, height: 520)
        static let ruleEditor = CGSize(width: 560, height: 620)
        /// The open notch, below the menu bar. Only as high as its card needs.
        static func notchBody(_ card: NotchCard) -> CGSize {
            let height: CGFloat =
                switch card {
                case .copies: 228
                case .shelf: 164
                case .controls, .timer, .stats, .meeting: 136
                }
            return CGSize(width: 480, height: height)
        }
        static let dockCard: CGFloat = 300
        static let dockNote: CGFloat = 200
        static let notchSwitch: CGFloat = 60
        static let notchSwitchIcon: CGFloat = 34
        /// Where a screen has no notch.
        static let notchPill = CGSize(width: 120, height: 8)
        static let notchTab: CGFloat = 44
        static let notchTile: CGFloat = 76
        static let notchIcon: CGFloat = 48
        static let notchRow: CGFloat = 40
        static let notchButton: CGFloat = 84
        static let toolHeader: CGFloat = 52
        /// Room for the window's close button.
        static let closeButton: CGFloat = 40
        static let pill: CGFloat = 32
        static let toolTile: CGFloat = 122
        static let toolBadge: CGFloat = 58
        static let appChip: CGFloat = 170
        /// A small window with a question or the stats.
        static let offer: CGFloat = 320
        static let clickRing: CGFloat = 44
        static let statsGraph: CGFloat = 44
        static let statsList: CGFloat = 112
        /// A list inside a page, with its own scrolling.
        static let toolList: CGFloat = 320
        static let hitTarget: CGFloat = 44
        static let historyBar: CGFloat = 64
        static let historyRow: CGFloat = 48
        static let historyPicture = CGSize(width: 44, height: 32)
        static let historyFilter: CGFloat = 30
        static let historyHint: CGFloat = 28
        /// Between the text cursor and the hint in an empty field.
        static let caretGap: CGFloat = 3
        /// Nine rows, one for each of ⌘1 to ⌘9.
        static let historyList: CGFloat = 448
        static let previewLargest = CGSize(width: 480, height: 420)
        static let previewSmallest = CGSize(width: 300, height: 96)
        static let previewColor = CGSize(width: 300, height: 190)
        static let previewHeader: CGFloat = 52
        static let previewChip: CGFloat = 22
        static let previewInset = NSSize(width: 16, height: 8)
        /// For the shadow. No more than the gap, so this window never lies under the resting pointer.
        static let previewRoom = previewGap
        /// Between the pointer and the preview.
        static let previewGap: CGFloat = 14
        /// With room for the shadow on every side.
        static let historyWindow = CGSize(width: 760, height: 700)
        /// Where the search field starts, as a share of the screen's height.
        static let historyTop: CGFloat = 0.18
    }

    enum Typeface {
        static let title = Font.system(size: 26, weight: .bold)
        static let heading = Font.system(size: 16, weight: .bold)
        static let body = Font.system(size: 15)
        static let label = Font.system(size: 14, weight: .semibold)
        static let note = Font.system(size: 13)
        static let pageTitle = Font.system(size: 22, weight: .bold)
        static let row = Font.system(size: 13)
        static let rowChosen = Font.system(size: 13, weight: .semibold)
        static let caption = Font.system(size: 11, weight: .medium)
        static let countdown = Font.system(size: 44, weight: .semibold)
        static let zoneIcon = Font.system(size: 26)
        static let smallIcon = Font.system(size: 16)
        static let search = Font.system(size: 24)
        @MainActor static let previewText = NSFont.systemFont(ofSize: 13)
    }
}
