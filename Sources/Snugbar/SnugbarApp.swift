import AppKit

/// Started without a SwiftUI scene: macOS can open the empty window that such a scene brings along.
@main
@MainActor
enum SnugbarApp {
    /// The app itself doesn't keep its delegate.
    private static let delegate = AppDelegate()
    private static var update: UpdateRun?

    static func main() {
        let arguments = CommandLine.arguments
        if arguments.count == 3, arguments[1] == CleanScan.argument {
            exit(CleanScan.runAsProcess(arguments[2]))
        }
        if arguments.count > 2, arguments[1] == ArchiveProgram.argument {
            exit(ArchiveProgram.runAsProcess(Array(arguments[2...])))
        }
        if arguments.count == 3, arguments[1] == AppleDockSwitch.argument {
            AppleDockSwitch(file: URL(filePath: arguments[2])).guardParent()
            exit(0)
        }
        if arguments.count == 3, arguments[1] == TorrentProcess.argument {
            TorrentProcess.runAsProcess(arguments[2])
        }
        let app = NSApplication.shared
        // Opened while an older copy runs: only takes its place.
        if let update = UpdateRun.ifNeeded() {
            self.update = update
            app.delegate = update
            app.setActivationPolicy(.accessory)
            return app.run()
        }
        app.delegate = delegate
        app.mainMenu = MainMenu.make { delegate.settingsWindow.show() }
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let longestQuit = 3.0

    let model = PadModel(store: ConfigStore())
    private(set) lazy var controller = PadController(
        model: model, runner: ActionRunner(copies: history, tools: tools), copies: history)
    private(set) lazy var tools = ToolHost(settings: model.store)
    private(set) lazy var history = HistoryController(settings: model.store, runner: ActionRunner())
    private(set) lazy var versions = NewVersions(settings: model.store)
    private(set) lazy var permissionWindow = PermissionWindow { [weak self] in self?.start() }
    private(set) lazy var settingsWindow = SettingsWindow(
        model: model, history: history, tools: tools,
        actions: SettingsView.Actions(
            setSuspended: { [weak self] in
                self?.controller.isSuspended = $0
                self?.history.isSuspended = $0
                self?.tools.isSuspended = $0
            },
            setPadEnabled: { [weak self] in self?.controller.setEnabled($0) },
            allowAccess: { [weak self] in self?.permissionWindow.show() },
            versions: versions))
    private var overlay: OverlayPanel?
    private var statusItem: StatusItem?
    private var toolIcons: ToolIcons?
    private var toolWindows: ToolWindows?
    private let handover = HandoverFiles()
    private let message = MessagePanel()
    private var hasReplied = false
    private var hasStarted = false
    private var waitingFiles: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.accessory)
        StagePresence.shared.isEnabled = true
        overlay = OverlayPanel(model: model)
        history.openSettings = { [weak self] in self?.settingsWindow.show(.saving) }
        toolWindows = ToolWindows(
            store: model.store, tools: tools,
            openPage: { [weak self] in self?.settingsWindow.show(SettingsPane($0)) },
            allowAccess: { [weak self] in self?.permissionWindow.show() })
        tools.openWindow = { [weak self] in self?.toolWindows?.open($0) }
        tools.closeWindow = { [weak self] in self?.toolWindows?.close($0) }
        tools.copies = history
        tools.openPage = { [weak self] in self?.settingsWindow.show(SettingsPane($0)) }
        history.model.picker = ToolPicker(store: model.store, tools: tools)
        history.openTool = { [weak self] in self?.toolWindows?.open($0) }
        history.openAllTools = { [weak self] in self?.settingsWindow.show(.tools) }
        controller.onUse = { [weak self] in self?.tools.keys?.zoneUsed($0) }
        history.allowAccess = { [weak self] in self?.permissionWindow.show() }
        statusItem = StatusItem(
            model: model, history: history, tools: tools, versions: versions,
            actions: StatusItem.Actions(
                setPadEnabled: { [weak self] in self?.controller.setEnabled($0) },
                allowAccess: { [weak self] in self?.permissionWindow.show() },
                retry: { [weak self] in self?.start() },
                openSettings: { [weak self] in self?.settingsWindow.show() }))
        toolIcons = ToolIcons(store: model.store, tools: tools) { [weak self] in
            self?.settingsWindow.show(SettingsPane($0))
        }
        let received = handover.take()
        start(with: received)
        versions.start()
        hasStarted = true
        if CommandLine.arguments.contains(UpdateRun.done) { finishUpdate(received) }
        if !CommandLine.arguments.contains(UpdateRun.done),
            !CommandLine.arguments.contains(UpdateRun.unchanged)
        {
            // Left by an update that was cut short.
            let package = UpdatePackage()
            if !package.holds(Bundle.main.bundleURL) { Task { await package.clear() } }
        }
        // Left hidden, for example by a power cut, and the Dock isn't used any more.
        if !model.store.settings.dock.isOn { AppleDockSwitch.usual.giveBack() }
        openFiles([])
        if model.problem == .needsPermission { permissionWindow.show() }
    }

    /// Safe to call again, for example after permission is granted.
    func start(with received: Handover? = nil) {
        controller.start()
        history.start()
        tools.start(with: received)
    }

    private func finishUpdate(_ received: Handover?) {
        message.show(Strings.updated(AppVersion.current), symbol: "checkmark", seconds: 2.5)
        if received?.hadSettingsOpen == true { settingsWindow.show() }
    }

    /// Archives and torrents from the Finder, and magnet links from a browser. macOS can send them before the app has finished starting.
    func application(_ application: NSApplication, open urls: [URL]) { openFiles(urls) }

    private func openFiles(_ urls: [URL]) {
        waitingFiles += urls.filter { $0.isFileURL || Torrents.isTorrent($0) }
        guard hasStarted, !waitingFiles.isEmpty else { return }
        let torrents = waitingFiles.filter(Torrents.isTorrent)
        let files = waitingFiles.filter { !Torrents.isTorrent($0) }
        waitingFiles = []
        if !torrents.isEmpty {
            if let tool = tools.torrents { tool.open(torrents) } else { settingsWindow.show(.torrents) }
        }
        guard !files.isEmpty else { return }
        // Off: the page says what it is, and has the switch.
        guard let archives = tools.archives else { return settingsWindow.show(.archives) }
        archives.open(files, isQuiet: true)
    }

    /// Opening Snugbar again while it runs.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        settingsWindow.show()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Quitting never hangs: after a few seconds it goes on without the rest. This is a timer and not a task,
        // because tasks can't run here when quitting was itself started by one.
        let limit = Timer(timeInterval: Self.longestQuit, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.reply() }
        }
        RunLoop.main.add(limit, forMode: .common)
        RunLoop.main.add(limit, forMode: .modalPanel)
        Task {
            await history.finish()
            reply()
        }
        return .terminateLater
    }

    private func reply() {
        guard !hasReplied else { return }
        hasReplied = true
        NSApplication.shared.reply(toApplicationShouldTerminate: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
        history.stop()
        toolIcons?.stop()
        versions.stop()
        if handover.isAsked {
            var next = tools.handOver()
            next.hadSettingsOpen = settingsWindow.isOpen
            handover.leave(next)
        } else {
            tools.stop()
        }
        model.store.flush()
    }
}
