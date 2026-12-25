import SnugbarCore
import SwiftUI

/// The files of an app: one that was just deleted, or one that the user chose.
struct LeftoverView: View {
    let tool: Uninstaller
    @State private var isAsking = false

    private func title(_ review: Uninstaller.Review) -> String {
        if review.isOld { return Strings.filesOf(review.app.name) }
        return review.isInstalled ? review.app.name : Strings.appWasRemoved(review.app.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            if let review = tool.review {
                HStack(spacing: Theme.Space.medium) {
                    AppIcon(bundleID: review.app.bundleID, size: Theme.Size.hitTarget)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(review))
                            .font(Theme.Typeface.heading)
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
                    FilledButton(
                        title: review.isInstalled || review.isOld ? Strings.cancel : Strings.keepFiles,
                        kind: .plain,
                        fillsWidth: true
                    ) {
                        tool.keepFiles()
                    }
                    .disabled(tool.isWorking)
                    FilledButton(title: Strings.moveToTrash, kind: .primary, fillsWidth: true) {
                        // For a deleted app this window is the question already.
                        if review.isInstalled || review.isOld {
                            isAsking = true
                        } else {
                            Task { await tool.removeChosen() }
                        }
                    }
                    .disabled(review.chosen.isEmpty || tool.isWorking)
                }
            }
        }
        .padding([.horizontal, .bottom], Theme.Space.large)
        .alert(Strings.removeAsk(tool.review?.app.name ?? ""), isPresented: $isAsking) {
            Button(Strings.moveToTrash) { Task { await tool.removeChosen() } }
            Button(Strings.cancel, role: .cancel) {}
        } message: {
            let count = tool.review?.chosen.count ?? 0
            Text(tool.review?.isOld == true ? Strings.removeOldNote(count) : Strings.removeNote(count))
        }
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
