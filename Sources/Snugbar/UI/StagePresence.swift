import AppKit

/// Stage Manager gives windows of a menu bar app no place of their own: behind another app they are lost. So while one of
/// our windows is open there, Snugbar is an ordinary app with a Dock icon.
@MainActor
final class StagePresence {
    static let shared = StagePresence()

    private var windows: Set<ObjectIdentifier> = []
    private let isStageOn: () -> Bool
    private let setPolicy: (NSApplication.ActivationPolicy) -> Void
    private var isOrdinary = false
    /// Off in tests, which run in a process that isn't Snugbar.
    var isEnabled = false

    init(
        isStageOn: @escaping () -> Bool = {
            UserDefaults(suiteName: "com.apple.WindowManager")?.bool(forKey: "GloballyEnabled") == true
        },
        setPolicy: @escaping (NSApplication.ActivationPolicy) -> Void = {
            NSApplication.shared.setActivationPolicy($0)
        }
    ) {
        self.isStageOn = isStageOn
        self.setPolicy = setPolicy
    }

    /// Before the window is shown, so Stage Manager sees an ordinary app from the start.
    func opened(_ window: NSWindow) {
        windows.insert(ObjectIdentifier(window))
        guard isEnabled, !isOrdinary, isStageOn() else { return }
        isOrdinary = true
        setPolicy(.regular)
    }

    func closed(_ window: NSWindow) {
        windows.remove(ObjectIdentifier(window))
        guard isOrdinary, windows.isEmpty else { return }
        isOrdinary = false
        setPolicy(.accessory)
    }
}
