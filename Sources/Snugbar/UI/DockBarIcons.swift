import AppKit
import SnugbarCore

/// Icons of the Dock that the user also, or only, wants in the menu bar.
@MainActor
final class DockBarIcons {
    private let dock: Dock
    private var icons: [String: Icon] = [:]
    private var timer: Timer?
    private var isStopped = false

    init(dock: Dock) {
        self.dock = dock
        follow()
    }

    func stop() {
        isStopped = true
        timer?.invalidate()
        timer = nil
        for icon in icons.values { icon.remove() }
        icons = [:]
    }

    private func follow() {
        guard !isStopped else { return }
        let looks = withObservationTracking {
            dock.barTiles.map { ($0, Self.look(of: $0, in: dock, at: .now)) }
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
        let wanted = Set(looks.map(\.0.id))
        for id in icons.keys where !wanted.contains(id) { icons.removeValue(forKey: id)?.remove() }
        for (tile, look) in looks {
            let icon = icons[tile.id] ?? Icon(tile, dock: dock)
            icons[tile.id] = icon
            icon.set(tile, look)
        }
        followTime(looks.map(\.0.kind))
    }

    /// Only a clock, a meeting and a running timer change without being told.
    private func followTime(_ kinds: [DockTile.Kind]) {
        timer?.invalidate()
        timer = nil
        let wait: TimeInterval
        if kinds.contains(.widget(.timer)), dock.countdown.isRunning {
            wait = 1
        } else if kinds.contains(.widget(.clock)) || kinds.contains(.widget(.meeting)) {
            wait = 60 - Date.now.timeIntervalSince1970.truncatingRemainder(dividingBy: 60) + 0.05
        } else {
            return
        }
        let timer = Timer(timeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    struct Look: Equatable {
        var symbol: String?
        var text = ""
        /// A picture in colour. Symbols take the colour of the menu bar.
        var picture: NSImage?
    }

    static func look(of tile: DockTile, in dock: Dock, at now: Date) -> Look {
        guard case .widget(let widget) = tile.kind else {
            return Look(picture: DockPictures.picture(of: tile, isTrashFull: dock.isTrashFull))
        }
        switch widget {
        case .clock: return Look(text: now.formatted(date: .omitted, time: .shortened))
        case .battery:
            guard let battery = dock.battery else { return Look(symbol: "powerplug.fill") }
            return Look(symbol: battery.symbol, text: Strings.percent(battery.percent))
        case .activity:
            let stats = dock.tools?.stats
            return Look(
                symbol: "cpu",
                text:
                    "\(Strings.share(stats?.processor.values.last)) · \(Strings.share(stats?.memory.values.last))"
            )
        case .timer:
            let left = dock.countdown.left(at: now)
            return Look(
                symbol: dock.countdown.isPaused ? "pause.fill" : "timer", text: left.map(Strings.clock) ?? "")
        case .awake:
            return Look(symbol: dock.tools?.awake?.isAwake == true ? "cup.and.saucer.fill" : "cup.and.saucer")
        case .microphone: return Look(symbol: dock.tools?.micMute?.isMuted == true ? "mic.slash.fill" : "mic")
        case .mirror: return Look(symbol: "person.crop.square")
        case .meeting:
            let next = dock.meeting.flatMap { $0.end > now ? $0 : nil }
            return Look(symbol: "calendar", text: next.map { Strings.meetingWhen($0, at: now) } ?? "")
        case .notes: return Look(symbol: "note.text")
        case .copies: return Look(symbol: "list.clipboard")
        case .network:
            let stats = dock.tools?.stats
            return Look(
                text: "↓ \(stats?.received.values.last.map(ShortNumber.speed) ?? "–")  "
                    + "↑ \(stats?.sent.values.last.map(ShortNumber.speed) ?? "–")")
        case .storage:
            return Look(symbol: "internaldrive", text: Strings.storage(dock.tools?.stats?.free))
        }
    }

    @MainActor
    private final class Icon: NSObject {
        private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        private unowned let dock: Dock
        private var tile: DockTile
        private var shown: Look?

        init(_ tile: DockTile, dock: Dock) {
            self.tile = tile
            self.dock = dock
            super.init()
            item.button?.target = self
            item.button?.action = #selector(clicked)
            item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            item.button?.imagePosition = .imageLeading
            item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        }

        func remove() { NSStatusBar.system.removeStatusItem(item) }

        func set(_ tile: DockTile, _ look: Look) {
            self.tile = tile
            guard look != shown else { return }
            shown = look
            let name = DockPictures.name(of: tile)
            if let picture = look.picture?.copy() as? NSImage {
                picture.size = NSSize(width: 18, height: 18)
                item.button?.image = picture
            } else {
                item.button?.image = look.symbol.flatMap {
                    NSImage(systemSymbolName: $0, accessibilityDescription: name)
                }
            }
            item.button?.title = look.text
            item.button?.toolTip = name
            item.button?.setAccessibilityLabel(look.text.isEmpty ? name : "\(name) \(look.text)")
        }

        @objc private func clicked() {
            guard let button = item.button else { return }
            let event = NSApplication.shared.currentEvent
            if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
                dock.showMenu(tile, from: .menuBar(button))
            } else {
                dock.click(tile, from: .menuBar(button))
            }
        }
    }
}

extension Battery {
    var symbol: String {
        if isPluggedIn { return "bolt.fill" }
        return switch percent {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }
}
