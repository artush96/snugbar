import SnugbarCore
import SwiftUI

/// One archive: what is inside, what it needs, and what became of it.
struct ArchiveView: View {
    @Bindable var tool: Archives
    @State private var search = ""
    @State private var isTarget = false
    @State private var packing: [URL]?

    var body: some View {
        VStack(spacing: Theme.Space.medium) {
            if let file = tool.file {
                HStack(spacing: Theme.Space.medium) {
                    Image(systemName: "doc.zipper").font(Theme.Typeface.zoneIcon).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(file.lastPathComponent).font(Theme.Typeface.label).lineLimit(2)
                            .truncationMode(.middle)
                        if let contents = tool.contents {
                            Text(Strings.archiveSummary(contents.entries.count, contents.size))
                                .font(Theme.Typeface.note).foregroundStyle(Theme.Palette.onWindowMuted)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding([.horizontal, .bottom], Theme.Space.large)
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in
            guard !tool.isBusy, !urls.isEmpty else { return false }
            if urls.contains(where: { ArchiveRules.isArchive($0.lastPathComponent) }) {
                tool.open(urls, isQuiet: false)
            } else {
                packing = urls
            }
            return true
        } isTargeted: {
            isTarget = $0
        }
        .overlay {
            if isTarget {
                RoundedRectangle(cornerRadius: Theme.Radius.panel)
                    .strokeBorder(Theme.Palette.emphasis, lineWidth: 3)
                    .padding(Theme.Space.small)
                    .allowsHitTesting(false)
            }
        }
        .confirmationDialog(
            Strings.archivePackAsk,
            isPresented: Binding(get: { packing != nil }, set: { if !$0 { packing = nil } }),
            presenting: packing
        ) { files in
            Button(Strings.archiveZip) { Task { await tool.pack(files, asZip: true) } }
            Button(Strings.archiveTar) { Task { await tool.pack(files, asZip: false) } }
            Button(Strings.cancel, role: .cancel) {}
        }
    }

    @ViewBuilder private var content: some View {
        switch tool.state {
        case .empty: start
        case .reading: ProgressView(Strings.archiveReading)
        case .working:
            VStack(spacing: Theme.Space.medium) {
                if let progress = tool.progress {
                    ProgressView(Strings.archiveWorking, value: progress)
                } else {
                    ProgressView(Strings.archiveWorking)
                }
                FilledButton(title: Strings.stop, kind: .plain) { tool.cancel() }
            }
        case .ready: list
        case .done(let place, let isComplete): done(place, isComplete: isComplete)
        case .failed(let failure): problem(failure)
        }
    }

    private var start: some View {
        VStack(spacing: Theme.Space.large) {
            Image(systemName: "doc.zipper").font(Theme.Typeface.title).accessibilityHidden(true)
            Text(Strings.archiveDrop).foregroundStyle(Theme.Palette.onWindowMuted)
                .multilineTextAlignment(.center)
            HStack(spacing: Theme.Space.small) {
                FilledButton(title: Strings.archivePack, kind: .plain) {
                    let files = Self.choose(withFolders: true)
                    if !files.isEmpty { packing = files }
                }
                FilledButton(title: Strings.archiveChoose, kind: .primary) {
                    let files = Self.choose(withFolders: false)
                    if !files.isEmpty { tool.open(files, isQuiet: false) }
                }
            }
        }
    }

    private static func choose(withFolders: Bool) -> [URL] {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = withFolders
        return panel.runModal() == .OK ? panel.urls : []
    }

    @ViewBuilder private var list: some View {
        let entries = tool.contents?.entries ?? []
        let query = search.trimmingCharacters(in: .whitespaces)
        let places = entries.indices.filter {
            !entries[$0].isFolder && (query.isEmpty || entries[$0].name.localizedStandardContains(query))
        }
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            if tool.contents?.hasOddNames == true || tool.encoding != .automatic { encodings }
            TextBox(title: Strings.archiveFind, prompt: Strings.archiveFind, text: $search)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(places, id: \.self) { place in
                        Toggle(
                            isOn: Binding(
                                get: { tool.chosen.contains(place) }, set: { tool.choose([place], $0) })
                        ) {
                            HStack {
                                Text(entries[place].name).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: Theme.Space.small)
                                if entries[place].size > 0 {
                                    Text(Strings.bytes(entries[place].size)).monospacedDigit()
                                        .foregroundStyle(Theme.Palette.onWindowMuted)
                                }
                            }
                        }
                        .toggleStyle(.checkbox)
                        .padding(.vertical, 5)
                    }
                }
            }
            HStack {
                let hasAll = tool.chosen.count == entries.count
                FilledButton(title: hasAll ? Strings.chooseNoApps : Strings.chooseAllApps, kind: .plain) {
                    tool.choose(Array(entries.indices), !hasAll)
                }
                Spacer()
                FilledButton(
                    title: hasAll ? Strings.archiveUnpack : Strings.archiveUnpackChosen, kind: .primary
                ) { Task { await tool.unpack() } }
                .disabled(tool.chosen.isEmpty)
                .opacity(tool.chosen.isEmpty ? 0.5 : 1)
            }
        }
    }

    private var encodings: some View {
        Picker(Strings.archiveNames, selection: $tool.encoding) {
            ForEach(NameEncoding.allCases, id: \.self) { Text(Strings.title(of: $0)).tag($0) }
        }
    }

    private func done(_ place: URL, isComplete: Bool) -> some View {
        VStack(spacing: Theme.Space.medium) {
            Image(systemName: isComplete ? "checkmark.circle" : "exclamationmark.triangle")
                .font(Theme.Typeface.title).accessibilityHidden(true)
            Text(isComplete ? Strings.archiveDone : Strings.archivePartly).multilineTextAlignment(.center)
            Text(place.lastPathComponent).font(Theme.Typeface.label).lineLimit(2).truncationMode(.middle)
            if tool.keptArchive { Notice(text: Strings.archiveKept) }
            HStack(spacing: Theme.Space.small) {
                next
                FilledButton(title: Strings.showInFinder, kind: .primary) {
                    NSWorkspace.shared.activateFileViewerSelecting([place])
                }
            }
        }
    }

    private var next: some View {
        FilledButton(
            title: tool.waiting.isEmpty ? Strings.archiveAnother : Strings.archiveNext, kind: .plain
        ) { tool.close() }
    }

    private func problem(_ failure: ArchiveFailure) -> some View {
        VStack(spacing: Theme.Space.medium) {
            Notice(text: Strings.text(of: failure))
            switch failure {
            case .needsPassword:
                SecureField(Strings.archivePassword, text: $tool.password)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await tool.tryAgain() } }
                again(Strings.archiveUnpack)
            case .oddNames:
                encodings
                ScrollView {
                    LazyVStack(alignment: .leading) {
                        ForEach(Array((tool.contents?.entries ?? []).enumerated()), id: \.offset) {
                            Text($0.element.name).lineLimit(1)
                        }
                    }
                }
                next
            case .tooLarge:
                HStack(spacing: Theme.Space.small) {
                    FilledButton(title: Strings.archiveAnyway, kind: .plain) {
                        Task { await tool.unpack(allowsLarge: true) }
                    }
                    FilledButton(title: Strings.cancel, kind: .primary) { tool.close() }
                }
            case .noRoom, .notWritable: again(Strings.archiveTryAgain)
            case .notReadable, .lockNotSupported, .stopped: next
            }
            Spacer(minLength: 0)
        }
    }

    private func again(_ title: String) -> some View {
        HStack(spacing: Theme.Space.small) {
            next
            FilledButton(title: title, kind: .primary) { Task { await tool.tryAgain() } }
        }
    }
}
