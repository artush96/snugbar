import AppKit
import Carbon.HIToolbox
import Observation
import SnugbarCore

/// Shows the keys you press, for people who watch your screen. It reads keys only while it is showing or recording, and
/// that always ends by itself. It never starts with the Mac or with Snugbar.
@MainActor
@Observable
final class ShowKeys: Tool {
    enum Problem: Equatable {
        case refused, noFolder
        case file(KeyFile.Failure)
    }

    private static let tick = 0.25

    private(set) var isShowing = false
    private(set) var isRecording = false
    private(set) var stream = KeyStream()
    /// The user is in a password field. Then macOS shows us nothing, and we say why nothing appears.
    private(set) var isSecret = false
    private(set) var end: Date?
    private(set) var problem: Problem?
    private(set) var isShortcutTaken = false

    @ObservationIgnored let settings: ConfigStore
    @ObservationIgnored private let tap: any KeyTapping
    @ObservationIgnored private let readsSecret: () -> Bool
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let showsWindow: Bool
    @ObservationIgnored private let hotKey = HotKey()
    @ObservationIgnored private var panel: KeysPanel?
    @ObservationIgnored private var file: KeyFile?
    @ObservationIgnored private var lines = KeyLines()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var listeners: [(NotificationCenter, any NSObjectProtocol)] = []
    @ObservationIgnored private var seesClicks = false

    @ObservationIgnored var isSuspended = false {
        didSet { if isSuspended != oldValue { followShortcut() } }
    }

    init(
        settings: ConfigStore, tap: any KeyTapping = KeyTap(),
        readsSecret: @escaping () -> Bool = { IsSecureEventInputEnabled() },
        now: @escaping () -> Date = { .now }, showsWindow: Bool = true
    ) {
        self.settings = settings
        self.tap = tap
        self.readsSecret = readsSecret
        self.now = now
        self.showsWindow = showsWindow
        hotKey.onPress = { [weak self] in
            // Nobody sees a refusal otherwise.
            do { try self?.run(.toggleKeys) } catch { NSSound.beep() }
        }
    }

    private var options: KeysSettings { settings.settings.keys }
    var isActive: Bool { isShowing || isRecording }
    private var isVisible: Bool { isShowing || isRecording && options.showsWhileRecording }

    /// Only shows. A button on the trackpad may come from someone else's layout, so it never starts a recording.
    func run(_ action: ToolAction) throws(ActionFailure) {
        toggle()
        if problem == .refused { throw .keysRefused }
    }

    func toggle() {
        if isShowing {
            isShowing = false
            follow()
        } else {
            problem = nil
            isShowing = true
            follow()
        }
    }

    /// Call only from a button in Snugbar's own window.
    func startRecording() {
        problem = nil
        guard let folder = options.folder else {
            problem = .noFolder
            return
        }
        do throws(KeyFile.Failure) {
            let file = try KeyFile(folder: folder)
            try file.add(Strings.keysFileStart, at: now())
            self.file = file
            isRecording = true
            follow()
        } catch {
            problem = .file(error)
        }
    }

    func stopRecording() {
        guard isRecording else { return }
        write(lines.finish(at: nil))
        if isRecording { note(Strings.keysFileEnd) }
        isRecording = false
        file = nil
        follow()
    }

    func turnOff() {
        stopRecording()
        isShowing = false
        follow()
    }

    func stop() {
        turnOff()
        hotKey.stop()
    }

    func settingsChanged() {
        followShortcut()
        if isActive { follow() }
    }

    /// A button on the trackpad pad was used.
    func zoneUsed(_ title: String) {
        guard isVisible, options.showsZones else { return }
        stream.add(KeyPress(title, .zone), at: now())
    }

    // MARK: Listening

    private func follow() {
        guard isActive else { return endListening() }
        if timer == nil || seesClicks != options.showsClicks {
            seesClicks = options.showsClicks
            let isAllowed = tap.start(
                seesClicks: seesClicks, onKey: { [weak self] in self?.pressed($0) },
                onClick: { [weak self] in self?.clicked() })
            guard isAllowed else {
                file = nil
                isRecording = false
                isShowing = false
                endListening()
                problem = .refused
                return
            }
        }
        if timer == nil { beginListening() }
        if isVisible, showsWindow {
            if panel == nil { panel = KeysPanel(tool: self) }
            panel?.place()
        } else {
            panel?.close()
            panel = nil
            stream.clear()
        }
    }

    private func beginListening() {
        end = now().addingTimeInterval(Double(options.turnsOffAfter) * 60)
        let timer = Timer(timeInterval: Self.tick, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        timer.tolerance = Self.tick / 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        let workspace = NSWorkspace.shared.notificationCenter
        for (center, name) in [
            (workspace, NSWorkspace.willSleepNotification),
            (workspace, NSWorkspace.sessionDidResignActiveNotification),
            (DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked")),
        ] {
            let listener = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.turnOff() }
            }
            listeners.append((center, listener))
        }
    }

    private func endListening() {
        tap.stop()
        timer?.invalidate()
        timer = nil
        for (center, listener) in listeners { center.removeObserver(listener) }
        listeners = []
        panel?.close()
        panel = nil
        stream.clear()
        lines = KeyLines()
        isSecret = false
        end = nil
    }

    private func pressed(_ key: KeyFacts) {
        // macOS doesn't send keys then. This is the second lock on the same door.
        guard !readsSecret(), let press = KeyPress(key) else { return }
        let date = now()
        if isVisible, options.showsAll || press.kind == .shortcut { stream.add(press, at: date) }
        if isRecording, options.recordsAll || press.kind == .shortcut { write(lines.add(press, at: date)) }
    }

    private func clicked() {
        if isVisible { panel?.ring() }
    }

    /// Also called by tests, which can't wait for the time to pass.
    func look() {
        let date = now()
        if let end, date >= end { return turnOff() }
        let secret = readsSecret()
        if secret != isSecret {
            isSecret = secret
            if secret, isRecording {
                write(lines.finish(at: nil))
                note(Strings.keysFileSecret)
            }
        }
        if !stream.captions.isEmpty { stream.expire(at: date, after: options.staysFor) }
        if isRecording { write(lines.finish(at: date)) }
    }

    private func write(_ caption: KeyCaption?) {
        guard let caption else { return }
        save(caption.label, at: caption.start)
    }

    private func note(_ text: String) { save(text, at: now()) }

    private func save(_ text: String, at date: Date) {
        do throws(KeyFile.Failure) {
            try file?.add(text, at: date)
        } catch {
            file = nil
            isRecording = false
            problem = .file(error)
            follow()
        }
    }

    private func followShortcut() {
        isShortcutTaken = !hotKey.set(isSuspended ? nil : options.shortcut)
    }
}

extension KeyPress {
    /// - Returns: nil for a key that shows nothing.
    @MainActor init?(_ key: KeyFacts) {
        let isSpace = Int(key.keyCode) == kVK_Space
        let kind = KeyPress.kind(
            hasCommand: key.modifiers.contains(.command), hasControl: key.modifiers.contains(.control),
            hasOption: key.modifiers.contains(.option),
            isSpecial: KeyNames.isSpecial(key.keyCode) && !isSpace,
            isFunctionKey: KeyNames.isFunctionKey(key.keyCode))
        guard kind == .typed else {
            self.init(
                KeyNames.describe(Shortcut(keyCode: key.keyCode, modifiers: key.modifiers)), kind)
            return
        }
        let text = String(
            key.characters.unicodeScalars.filter {
                !$0.properties.isDefaultIgnorableCodePoint
                    && $0.properties.generalCategory != .control
                    && $0.properties.generalCategory != .privateUse
            })
        guard !text.isEmpty else { return nil }
        self.init(text, .typed)
    }
}
