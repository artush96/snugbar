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
        static let window = Color.white
        static let onWindowMuted = Color(red: 0.290, green: 0.314, blue: 0.345)
        static let quiet = Color(red: 0.925, green: 0.933, blue: 0.941)
        static let field = Color.white
        static let fieldEdge = Color(red: 0.553, green: 0.576, blue: 0.608)
        static let sidebar = Color(red: 0.961, green: 0.961, blue: 0.965)
        static let trackpad = Color(red: 0.788, green: 0.800, blue: 0.816)
        static let warning = Color(red: 1.0, green: 0.914, blue: 0.769)
        static let finger = Color(red: 0.851, green: 0.553, blue: 0.424)
        static let fingernail = Color(red: 0.965, green: 0.804, blue: 0.714)
        /// Behind text on glass, so it stays readable over any wallpaper. Follows light and dark mode.
        static let glassTint = Color(nsColor: .windowBackgroundColor).opacity(0.35)
        static let glassSolid = Color(nsColor: .windowBackgroundColor)
        static let glassSelection = Color.primary.opacity(0.14)
        static let glassHover = Color.primary.opacity(0.07)
        static let glassMuted = Color.primary.opacity(0.8)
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
        static let history: CGFloat = 32
        static let historyRow: CGFloat = 24
        static let historyPicture: CGFloat = 6
    }

    enum Size {
        /// The pad keeps the built-in trackpad's proportions, about 143 by 85 mm.
        static let pad = CGSize(width: 640, height: 381)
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
        static let settingsMinimum = CGSize(width: 1000, height: 620)
        static let sidebar: CGFloat = 220
        static let inspector: CGFloat = 330
        static let editorRow: CGFloat = 118
        static let controlsEditor: CGFloat = 440
        static let generalWidth: CGFloat = 780
        static let picker = CGSize(width: 420, height: 520)
        static let stepPicker = CGSize(width: 420, height: 640)
        static let rowIcon: CGFloat = 28
        static let rowTitle: CGFloat = 90
        static let smallIcon: CGFloat = 18
        static let appChip: CGFloat = 170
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
        static let zoneIcon = Font.system(size: 26)
        static let smallIcon = Font.system(size: 16)
        static let search = Font.system(size: 24)
    }
}
