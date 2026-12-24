import SnugbarCore
import SwiftUI

/// How a zone presents itself when the user hasn't chosen a name or icon.
extension Zone {
    func title(in layouts: [PadLayout]) -> String {
        if let name, !name.isEmpty { return name }
        return automaticTitle(in: layouts)
    }

    func automaticTitle(in layouts: [PadLayout]) -> String {
        guard let action else { return Strings.empty }
        switch action {
        case .openApp(_, let name), .runShortcut(_, let name): return name
        case .openFile(let path): return FileManager.default.displayName(atPath: path)
        case .openLink(let url): return url.host() ?? url.absoluteString
        case .shortcut(let shortcut): return MainActor.assumeIsolated { KeyNames.describe(shortcut) }
        case .media(let key): return key.title
        case .system(let action): return action.title
        case .sequence(let steps): return Strings.steps(steps.count)
        case .openClipboard: return Strings.openClipboard
        case .pasteCopy(let number): return Strings.pasteCopy(number)
        case .tool(let action): return action.title
        case .goToLayout(let id): return layouts.first { $0.id == id }?.name ?? Strings.missingLayout
        }
    }

    var automaticSymbol: String {
        switch action {
        case nil: "plus"
        case .openApp: "app"
        case .openFile: "doc"
        case .openLink: "globe"
        case .shortcut: "keyboard"
        case .media(let key): key.symbol
        case .system(let action): action.symbol
        case .runShortcut: "square.stack.3d.up"
        case .goToLayout: "rectangle.grid.3x2"
        case .sequence: "square.stack"
        case .openClipboard: "list.clipboard"
        case .pasteCopy: "doc.on.clipboard"
        case .tool(let action): action.symbol
        }
    }
}

extension ToolAction {
    var title: String {
        switch self {
        case .toggleAwake: Strings.keepAwake
        case .toggleMic: Strings.micMutePane
        case .toggleMirror: Strings.mirror
        case .toggleKeys: Strings.showKeys
        }
    }

    var symbol: String {
        SettingsPane(tool).symbol
    }
}

extension MediaKey {
    var title: String {
        switch self {
        case .previous: Strings.previous
        case .playPause: Strings.playPause
        case .next: Strings.next
        case .volumeDown: Strings.volumeDown
        case .volumeUp: Strings.volumeUp
        case .mute: Strings.mute
        case .brightnessDown: Strings.brightnessDown
        case .brightnessUp: Strings.brightnessUp
        case .keyboardDown: Strings.keyboardDown
        case .keyboardUp: Strings.keyboardUp
        }
    }

    var symbol: String {
        switch self {
        case .previous: "backward.end"
        case .playPause: "playpause"
        case .next: "forward.end"
        case .volumeDown: "speaker.minus"
        case .volumeUp: "speaker.plus"
        case .mute: "speaker.slash"
        case .brightnessDown: "sun.min"
        case .brightnessUp: "sun.max"
        case .keyboardDown: "light.min"
        case .keyboardUp: "light.max"
        }
    }
}

extension SystemAction {
    var title: String {
        switch self {
        case .missionControl: Strings.missionControl
        case .appWindows: Strings.appWindows
        case .showDesktop: Strings.showDesktop
        }
    }

    var symbol: String {
        switch self {
        case .missionControl: "rectangle.3.group"
        case .appWindows: "macwindow.on.rectangle"
        case .showDesktop: "menubar.dock.rectangle"
        }
    }
}

extension EdgeSlider {
    var title: String {
        switch self {
        case .off: Strings.off
        case .volume: Strings.volume
        case .brightness: Strings.brightness
        case .keyboard: Strings.keyboardLight
        case .media: Strings.mediaSlider
        }
    }

    var symbol: String {
        switch self {
        case .off: "slash.circle"
        case .volume: "speaker.wave.2"
        case .brightness: "sun.max"
        case .keyboard: "light.max"
        case .media: "clock"
        }
    }
}

extension PadEdge {
    var title: String {
        switch self {
        case .top: Strings.top
        case .bottom: Strings.bottomPlace
        case .left: Strings.left
        case .right: Strings.right
        }
    }
}

extension EdgePart.Kind {
    var title: String {
        switch self {
        case .off: Strings.off
        case .slider: Strings.slider
        case .buttons: Strings.buttons
        }
    }
}

extension HoldKey {
    var title: String {
        switch self {
        case .rightCommand: Strings.rightCommand
        case .rightOption: Strings.rightOption
        case .leftControl: Strings.leftControl
        case .function: Strings.function
        }
    }

    var mark: String {
        switch self {
        case .rightCommand: "⌘"
        case .rightOption: "⌥"
        case .leftControl: "⌃"
        case .function: "fn"
        }
    }
}

/// The app's real icon, or a symbol.
struct ZoneIcon: View {
    let zone: Zone
    let size: CGFloat

    var body: some View {
        if zone.symbol == nil, case .openApp(let bundleID, _) = zone.action,
            let icon = AppIcons.icon(bundleID: bundleID)
        {
            Image(nsImage: icon).resizable().frame(width: size * 1.3, height: size * 1.3)
        } else {
            Image(systemName: zone.symbol ?? zone.automaticSymbol)
                .font(.system(size: size))
                .frame(height: size * 1.3)
        }
    }
}
