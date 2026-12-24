import ZonePadCore

extension PadLayout {
    static let starter: PadLayout = {
        let zones = [
            Zone(name: Strings.previous, symbol: "backward.end", action: .media(.previous)),
            Zone(name: Strings.playPause, symbol: "playpause", action: .media(.playPause)),
            Zone(name: Strings.next, symbol: "forward.end", action: .media(.next)),
            Zone(name: Strings.mute, symbol: "speaker.slash", action: .media(.mute)),
            Zone(name: Strings.volumeDown, symbol: "speaker.minus", action: .media(.volumeDown)),
            Zone(name: Strings.volumeUp, symbol: "speaker.plus", action: .media(.volumeUp)),
            Zone(
                name: Strings.screenshot, symbol: "camera.viewfinder",
                action: .shortcut(Shortcut(keyCode: 21, modifiers: [.command, .shift]))),  // 4
            Zone(
                name: Strings.lockScreen, symbol: "lock",
                action: .shortcut(Shortcut(keyCode: 12, modifiers: [.command, .control]))),  // Q
            Zone(name: "Safari", symbol: "safari", action: .openApp(bundleID: "com.apple.Safari")),
            Zone(name: "Terminal", symbol: "terminal", action: .openApp(bundleID: "com.apple.Terminal")),
            Zone(name: "Notes", symbol: "note.text", action: .openApp(bundleID: "com.apple.Notes")),
            Zone(name: "Finder", symbol: "folder", action: .openApp(bundleID: "com.apple.finder")),
        ]
        guard let layout = PadLayout(grid: PadGrid(columns: 4, rows: 3), zones: zones) else {
            preconditionFailure("The starter layout must fill its grid")
        }
        return layout
    }()
}
