import AppKit
import ScreenCaptureKit
import SnugbarCore

/// The windows of other apps, for the Dock. Tests replace it.
@MainActor
protocol WindowReading: AnyObject {
    var canRead: Bool { get }
    var canTakePictures: Bool { get }
    /// - Parameter app: the path of a running app.
    func windows(of app: String) async -> [AppWindow]
    /// Only of windows that lie on the screen in their real size.
    func pictures(of windows: [AppWindow], each: @escaping @MainActor (UInt32, NSImage) -> Void) async
    func bringUp(_ window: AppWindow) async
    func close(_ window: AppWindow) async
    /// Says in which app a window was minimised or came back. Call it again when apps were opened or ended.
    func follow(_ onChange: @escaping @MainActor (String) -> Void)
    func stop()
}

/// Titles and pictures stay in memory and are never logged.
@MainActor
final class AppWindows: WindowReading {
    /// An app that hangs must not hold us.
    nonisolated private static let patience: Float = 0.5
    private static let mostTries = 5
    /// In points.
    static let pictureSize = CGSize(width: 200, height: 125)

    private var watchers: [pid_t: Watcher] = [:]
    private var tries: [pid_t: Int] = [:]
    private var onChange: (@MainActor (String) -> Void)?

    var canRead: Bool { Permission.isGranted }
    var canTakePictures: Bool { Permission.canSeeScreen }

    private static func programs(at path: String? = nil) -> [(id: pid_t, path: String)] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, !app.isTerminated,
                let place = app.bundleURL.map(Files.plain), path == nil || path == place
            else { return nil }
            return (app.processIdentifier, place)
        }
    }

    // MARK: Reading

    func windows(of app: String) async -> [AppWindow] {
        guard canRead else { return [] }
        let programs = Self.programs(at: app)
        return await Task.detached(priority: .userInitiated) {
            programs.flatMap { program in
                Self.elements(of: program.id).map { element, id in
                    AppWindow(
                        id: id, process: program.id, app: program.path,
                        title: Self.value(element, kAXTitleAttribute) as? String ?? "",
                        size: Self.size(of: element),
                        isMinimized: Self.value(element, kAXMinimizedAttribute) as? Bool ?? false)
                }
            }
        }.value
    }

    private typealias GetNumber = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    /// The number of a window for the window server. Apple has no public way to it.
    nonisolated private static let getNumber: GetNumber? = {
        let path = "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices"
        guard let handle = dlopen(path, RTLD_NOW), let symbol = dlsym(handle, "_AXUIElementGetWindow") else {
            return nil
        }
        return unsafeBitCast(symbol, to: GetNumber.self)
    }()

    nonisolated private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    nonisolated private static func size(of element: AXUIElement) -> CGSize {
        var size = CGSize.zero
        guard let value = value(element, kAXSizeAttribute), CFGetTypeID(value) == AXValueGetTypeID()
        else { return size }
        // The type was checked just now.
        AXValueGetValue(unsafeDowncast(value, to: AXValue.self), .cgSize, &size)
        return size
    }

    /// Real windows only, no palettes or helpers.
    nonisolated private static func elements(of process: pid_t) -> [(AXUIElement, UInt32)] {
        guard let getNumber else { return [] }
        let app = AXUIElementCreateApplication(process)
        AXUIElementSetMessagingTimeout(app, patience)
        return (value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []).compactMap { element in
            AXUIElementSetMessagingTimeout(element, patience)
            var id: CGWindowID = 0
            guard getNumber(element, &id) == .success, id != 0,
                [kAXStandardWindowSubrole, kAXDialogSubrole]
                    .contains(value(element, kAXSubroleAttribute) as? String ?? "")
                    || value(element, kAXMinimizedAttribute) as? Bool == true
            else { return nil }
            return (element, id)
        }
    }

    // MARK: Pictures

    func pictures(of windows: [AppWindow], each: @escaping @MainActor (UInt32, NSImage) -> Void) async {
        guard canTakePictures, windows.contains(where: { !$0.isMinimized }),
            let content = try? await SCShareableContent.excludingDesktopWindows(
                true, onScreenWindowsOnly: true)
        else { return }
        for window in windows {
            guard !Task.isCancelled else { return }
            guard let real = content.windows.first(where: { $0.windowID == window.id }),
                window.isWhole(at: real.frame.size)
            else { continue }
            let options = SCStreamConfiguration()
            let scale = min(
                Self.pictureSize.width / real.frame.width, Self.pictureSize.height / real.frame.height, 1)
            options.width = max(Int(real.frame.width * scale * 2), 1)
            options.height = max(Int(real.frame.height * scale * 2), 1)
            options.showsCursor = false
            options.ignoreShadowsSingleWindow = true
            let filter = SCContentFilter(desktopIndependentWindow: real)
            let picture: CGImage? = try? await SCScreenshotManager.captureImage(
                contentFilter: filter, configuration: options)
            if let picture { each(window.id, NSImage(cgImage: picture, size: .zero)) }
        }
    }

    // MARK: Acting

    func bringUp(_ window: AppWindow) async {
        await Task.detached(priority: .userInitiated) {
            guard let element = Self.elements(of: window.process).first(where: { $0.1 == window.id })?.0
            else { return }
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            AXUIElementPerformAction(element, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(
                AXUIElementCreateApplication(window.process), kAXFrontmostAttribute as CFString,
                kCFBooleanTrue)
        }.value
    }

    /// Presses its red button, so the app can still ask to save.
    func close(_ window: AppWindow) async {
        await Task.detached(priority: .userInitiated) {
            guard let element = Self.elements(of: window.process).first(where: { $0.1 == window.id })?.0,
                let button = Self.value(element, kAXCloseButtonAttribute),
                CFGetTypeID(button) == AXUIElementGetTypeID()
            else { return }
            AXUIElementPerformAction(unsafeDowncast(button, to: AXUIElement.self), kAXPressAction as CFString)
        }.value
    }

    // MARK: Following

    /// Waits for messages of one app. macOS wakes us, nothing is polled.
    private final class Watcher: @unchecked Sendable {
        let path: String
        // Made once in the background, and used only on the main thread after that.
        private var observer: AXObserver?
        weak var owner: AppWindows?

        init(path: String) { self.path = path }

        /// Asks the app, so not on the main thread.
        func prepare(_ process: pid_t) -> Bool {
            var made: AXObserver?
            let result = AXObserverCreate(
                process,
                { _, _, _, info in
                    guard let info else { return }
                    let watcher = Unmanaged<Watcher>.fromOpaque(info).takeUnretainedValue()
                    // The messages arrive on the main thread, and end before the watcher goes away.
                    MainActor.assumeIsolated { watcher.tell() }
                }, &made)
            guard result == .success, let made else { return false }
            let app = AXUIElementCreateApplication(process)
            AXUIElementSetMessagingTimeout(app, AppWindows.patience)
            let me = Unmanaged.passUnretained(self).toOpaque()
            for name in [kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification] {
                guard AXObserverAddNotification(made, app, name as CFString, me) == .success else {
                    return false
                }
            }
            observer = made
            return true
        }

        @MainActor private func tell() { owner?.onChange?(path) }

        @MainActor func start(_ owner: AppWindows) {
            self.owner = owner
            guard let observer else { return }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }

        @MainActor func stop() {
            if let observer {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            }
            observer = nil
        }
    }

    func follow(_ onChange: @escaping @MainActor (String) -> Void) {
        self.onChange = onChange
        guard canRead else { return }
        let programs = Self.programs()
        for id in watchers.keys where !programs.contains(where: { $0.id == id }) {
            watchers.removeValue(forKey: id)?.stop()
        }
        tries = tries.filter { id, _ in programs.contains { $0.id == id } }
        for (id, path) in programs where watchers[id] == nil && tries[id, default: 0] < Self.mostTries {
            // An app that is still starting refuses at first.
            tries[id, default: 0] += 1
            let watcher = Watcher(path: path)
            Task { [weak self] in
                let isReady = await Task.detached(priority: .utility) { watcher.prepare(id) }.value
                guard isReady, let self, self.onChange != nil, self.watchers[id] == nil else { return }
                watcher.start(self)
                self.watchers[id] = watcher
            }
        }
    }

    func stop() {
        onChange = nil
        for watcher in watchers.values { watcher.stop() }
        watchers = [:]
        tries = [:]
    }
}
