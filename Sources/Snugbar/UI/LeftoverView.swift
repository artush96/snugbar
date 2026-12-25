import SnugbarCore
import SwiftUI

/// What a deleted app left behind, right after it was deleted.
struct LeftoverView: View {
    let tool: Uninstaller
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            if let review = tool.review {
                HStack(spacing: Theme.Space.medium) {
                    AppIcon(bundleID: review.app.bundleID, size: Theme.Size.hitTarget)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Strings.appWasRemoved(review.app.name)).font(Theme.Typeface.heading)
                        Text(Strings.chosenFiles(review.chosen.count, review.size))
                            .font(Theme.Typeface.row)
                            .foregroundStyle(Theme.Palette.onWindowMuted)
                    }
                }
                if let outcome = tool.outcome { OutcomeNotice(outcome: outcome) }
                if review.needsFullAccess { FullAccessNotice() }
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Space.medium) {
                        ForEach(review.files) { file in
                            FileRow(
                                title: (file.id as NSString).lastPathComponent, note: Strings.why(file),
                                path: file.id, size: file.size, isEnabled: !tool.isWorking,
                                isChosen: Binding(
                                    get: { review.chosen.contains(file.id) },
                                    set: { tool.choose(file.id, $0) }))
                        }
                    }
                    .padding(Theme.Space.medium)
                }
                .background(Theme.Palette.control, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
                Text(Strings.leftoverNote)
                    .font(Theme.Typeface.note)
                    .foregroundStyle(Theme.Palette.onWindowMuted)
                HStack(spacing: Theme.Space.small) {
                    FilledButton(title: Strings.keepFiles, kind: .plain, fillsWidth: true, action: close)
                    FilledButton(title: Strings.moveToTrash, kind: .primary, fillsWidth: true) {
                        Task { await tool.removeChosen() }
                    }
                    .disabled(review.chosen.isEmpty || tool.isWorking)
                }
            } else if let outcome = tool.outcome {
                OutcomeNotice(outcome: outcome)
                Spacer()
                FilledButton(title: Strings.close, kind: .plain, fillsWidth: true, action: close)
            }
        }
        .padding(Theme.Space.large)
        .padding(.top, Theme.Space.large)
    }
}

/// What happened, with the way to the switch when a permission is missing.
struct OutcomeNotice: View {
    let outcome: Uninstaller.Outcome

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.small) {
            Notice(text: Strings.text(of: outcome))
            switch outcome {
            case .needsFinder: Button(Strings.openSettings) { Permission.openAutomation() }
            case .needsFullAccess: Button(Strings.openSettings) { Permission.openFullAccess() }
            default: EmptyView()
            }
        }
    }
}

/// Before the user presses the button, so nothing stays behind by surprise.
struct FullAccessNotice: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.small) {
            Notice(text: Strings.fullAccessNeeded)
            Button(Strings.openSettings) { Permission.openFullAccess() }
        }
    }
}
