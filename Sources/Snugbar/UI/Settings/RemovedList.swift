import SwiftUI

/// What a tool moved to the Trash, each with a way back.
struct RemovedList: View {
    let removed: RemovedFiles
    let isWorking: Bool
    let putBack: @MainActor (UUID) async -> Void

    var body: some View {
        if !removed.groups.isEmpty {
            Section {
                ForEach(removed.groups) { group in
                    LabeledContent {
                        Button(Strings.putBack) { Task { await putBack(group.id) } }
                            .disabled(isWorking)
                            .accessibilityLabel(Strings.putBack(group.title))
                    } label: {
                        SettingLabel(title: group.title, note: Strings.removedNote(group))
                    }
                }
            } header: {
                Text(Strings.removedTitle)
            } footer: {
                FormNote(Strings.removedFooter)
            }
        }
    }
}

/// A line with a box to choose it, its size and a way to look at it in the Finder.
struct FileRow: View {
    let title: String
    let note: String
    let path: String
    let size: Int64?
    let isEnabled: Bool
    @Binding var isChosen: Bool

    var body: some View {
        HStack(spacing: Theme.Space.medium) {
            Toggle(isOn: $isChosen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).lineLimit(1).truncationMode(.middle)
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(Theme.Palette.onWindowMuted)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
            }
            .toggleStyle(.checkbox)
            .disabled(!isEnabled)
            Spacer(minLength: Theme.Space.small)
            Text(size.map(Strings.bytes) ?? Strings.unknownSize)
                .monospacedDigit()
                .foregroundStyle(Theme.Palette.onWindowMuted)
            Button(Strings.showInFinder, systemImage: "magnifyingglass") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help(Strings.showInFinder)
        }
    }
}
