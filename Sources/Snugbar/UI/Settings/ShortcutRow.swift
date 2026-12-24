import SnugbarCore
import SwiftUI

/// Records a shortcut that works in every app, and says why one can't be used.
struct ShortcutRow: View {
    let title: String
    @Binding var shortcut: Shortcut?
    let isTaken: Bool
    let setSuspended: @MainActor (Bool) -> Void
    @State private var isUnsafe = false

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: Theme.Space.small) {
                ShortcutRecorder(shortcut: shortcut, setSuspended: setSuspended, isSmall: true) { recorded in
                    isUnsafe = !recorded.isSafeEverywhere
                    if !isUnsafe { shortcut = recorded }
                }
                if shortcut != nil {
                    Button(Strings.remove) { shortcut = nil }
                }
            }
        }
        if isUnsafe {
            Notice(text: Strings.historyShortcutUnsafe)
        } else if isTaken {
            Notice(text: Strings.historyShortcutTaken)
        }
    }
}
