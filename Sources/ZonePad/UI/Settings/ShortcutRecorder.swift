import AppKit
import Carbon.HIToolbox
import SwiftUI
import ZonePadCore

/// Records one key press. Listens only inside ZonePad's own window, and only while recording.
struct ShortcutRecorder: View {
    let shortcut: Shortcut?
    let setSuspended: @MainActor (Bool) -> Void
    /// An ordinary button, for a form.
    var isSmall = false
    let record: (Shortcut) -> Void

    @State private var monitor: Any?

    var body: some View {
        Group {
            if isSmall {
                Button(title, action: toggle)
            } else {
                FilledButton(
                    title: title, kind: monitor == nil ? .primary : .accent, fillsWidth: true, action: toggle)
            }
        }
        .onDisappear(perform: stop)
    }

    private var title: String {
        if monitor != nil { return Strings.recording }
        return shortcut.map(KeyNames.describe) ?? Strings.record
    }

    private func toggle() { monitor == nil ? start() : stop() }

    private func start() {
        setSuspended(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode != UInt16(kVK_Escape) || !Shortcut.Modifiers(event.modifierFlags).isEmpty {
                record(Shortcut(keyCode: event.keyCode, modifiers: .init(event.modifierFlags)))
            }
            stop()
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        setSuspended(false)
    }
}

extension Shortcut.Modifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.command) { insert(.command) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.control) { insert(.control) }
    }
}
