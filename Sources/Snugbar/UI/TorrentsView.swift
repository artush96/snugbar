import SnugbarCore
import SwiftUI
import UniformTypeIdentifiers

struct TorrentsWindow: View {
    let store: ConfigStore
    let tool: Torrents

    var body: some View {
        Group {
            if let source = tool.offered.first {
                TorrentOffer(tool: tool, source: source).id(source.hash)
            } else {
                TorrentList(store: store, tool: tool)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard urls.contains(where: Torrents.isTorrent) else { return false }
            tool.open(urls)
            return true
        }
    }
}

private struct TorrentList: View {
    let store: ConfigStore
    let tool: Torrents
    @State private var link = ""
    @State private var asked: TorrentState?

    var body: some View {
        VStack(spacing: Theme.Space.medium) {
            HStack(spacing: Theme.Space.small) {
                TextBox(title: Strings.torrentsPaste, prompt: Strings.torrentsPaste, text: $link)
                    .onSubmit(add)
                FilledButton(title: Strings.torrentsAdd, kind: .primary, action: add)
                    .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if tool.hasUnreadable { Notice(text: Strings.torrentsUnreadable) }
            if let name = tool.notTrashed { Notice(text: Strings.torrentsNotTrashed(name)) }
            if tool.hasCrashed {
                Notice(text: Strings.torrentsCrashed)
                FilledButton(title: Strings.torrentsTryAgain, kind: .plain) { tool.tryAgain() }
            }
            if tool.torrents.isEmpty {
                VStack(spacing: Theme.Space.small) {
                    Image(systemName: "arrow.down.circle").font(.largeTitle).accessibilityHidden(true)
                    Text(Strings.torrentsEmpty).font(Theme.Typeface.heading)
                    Text(Strings.torrentsEmptyNote).font(Theme.Typeface.row)
                    Text(Strings.torrentsLegal).font(Theme.Typeface.note).padding(.top, Theme.Space.small)
                }
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.Palette.onWindowMuted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: Theme.Space.small) {
                        ForEach(tool.torrents) { torrent in
                            TorrentRow(tool: tool, torrent: torrent) { asked = torrent }
                        }
                    }
                }
            }
            HStack(spacing: Theme.Space.medium) {
                FilledButton(title: Strings.torrentsOpenFile, kind: .plain, action: choose)
                Spacer(minLength: 0)
                Text("↓ \(Strings.speed(tool.down))  ↑ \(Strings.speed(tool.up))")
                    .font(Theme.Typeface.row).monospacedDigit()
                    .foregroundStyle(Theme.Palette.onWindowMuted)
                Toggle(isOn: store.binding(\.torrents.isSlow)) {
                    Image(systemName: "tortoise.fill")
                }
                .toggleStyle(.button)
                .help(Strings.torrentsSlow)
                .accessibilityLabel(Strings.torrentsSlow)
            }
        }
        .padding([.horizontal, .bottom], Theme.Space.large)
        .confirmationDialog(
            asked.map { Strings.torrentsAskRemove($0.name) } ?? "",
            isPresented: Binding(get: { asked != nil }, set: { if !$0 { asked = nil } }), presenting: asked
        ) { torrent in
            Button(Strings.torrentsMoveToTrash, role: .destructive) {
                Task { await tool.remove(torrent, withFiles: true) }
            }
        } message: { _ in
            Text(Strings.torrentsRemoveNote)
        }
    }

    private func add() {
        if tool.open(text: link) { link = "" }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [UTType(filenameExtension: Torrents.ending)].compactMap(\.self)
        guard panel.runModal() == .OK else { return }
        tool.open(panel.urls)
    }
}

private struct TorrentRow: View {
    let tool: Torrents
    let torrent: TorrentState
    let askToRemove: () -> Void

    private var isOpen: Bool { tool.opened == torrent.hash }
    private var rests: Bool { [.paused, .done, .failed].contains(torrent.status) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.small) {
            HStack(spacing: Theme.Space.small) {
                Button {
                    tool.show(torrent.hash)
                } label: {
                    HStack(spacing: Theme.Space.small) {
                        Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                            .font(Theme.Typeface.note).frame(width: Theme.Space.medium)
                        Text(torrent.name).font(Theme.Typeface.rowChosen).lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(torrent.name)
                button(
                    rests ? "play.fill" : "pause.fill",
                    rests ? Strings.torrentsGoOn : Strings.torrentsPause
                ) { tool.toggle(torrent) }
                button("magnifyingglass", Strings.torrentsReveal) { tool.reveal(torrent) }
                menu
            }
            ProgressView(value: torrent.status == .checking ? torrent.checked : torrent.progress)
                .tint(torrent.progress == 1 ? Theme.Palette.granted : Theme.Palette.switchOn)
                .accessibilityLabel(torrent.name)
            Text(Strings.status(of: torrent)).font(Theme.Typeface.note).monospacedDigit()
                .foregroundStyle(Theme.Palette.onWindowMuted)
            if isOpen { TorrentDetails(tool: tool, torrent: torrent) }
        }
        .padding(Theme.Space.medium)
        .background(Theme.Palette.control, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .contextMenu { actions }
    }

    private func button(_ symbol: String, _ title: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: symbol)
                .frame(width: Theme.Size.hitTarget, height: Theme.Size.hitTarget)
                .contentShape(Circle())
        }
        .buttonStyle(HoverButtonStyle(shape: Circle()))
        .help(title)
        .accessibilityLabel(title)
    }

    private var menu: some View {
        Menu {
            actions
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(Strings.torrentsMore)
    }

    @ViewBuilder private var actions: some View {
        Button(Strings.torrentsReveal) { tool.reveal(torrent) }
        Button(Strings.torrentsCopyLink) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(torrent.magnet, forType: .string)
        }
        Divider()
        Toggle(
            Strings.torrentsInOrder,
            isOn: Binding(
                get: { torrent.isInOrder }, set: { tool.send(.inOrder(torrent.hash, $0)) }))
        Button(Strings.torrentsAskAgain) { tool.send(.ask(torrent.hash)) }.disabled(rests)
        Button(Strings.torrentsCheck) { tool.send(.check(torrent.hash)) }.disabled(torrent.root == nil)
        Divider()
        Button(Strings.torrentsRemove) { Task { await tool.remove(torrent, withFiles: false) } }
        Button(Strings.torrentsRemoveFiles, role: .destructive, action: askToRemove)
            .disabled(torrent.root == nil)
    }
}

private struct TorrentDetails: View {
    /// More rows only make the window slow.
    private static let most = 500

    let tool: Torrents
    let torrent: TorrentState

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.small) {
            Divider()
            if let files = torrent.files {
                LazyVStack(alignment: .leading, spacing: Theme.Space.small) {
                    ForEach(Array(files.prefix(Self.most).enumerated()), id: \.offset) { number, file in
                        row(file, number)
                    }
                }
            } else {
                Text(Strings.torrentsNoFiles).foregroundStyle(Theme.Palette.onWindowMuted)
            }
            if let trackers = torrent.trackers, !trackers.isEmpty {
                Text(Strings.torrentsTrackers).font(Theme.Typeface.rowChosen)
                ForEach(Array(trackers.enumerated()), id: \.offset) { _, tracker in
                    HStack(spacing: Theme.Space.small) {
                        Image(
                            systemName: tracker.isWorking == true
                                ? "checkmark.circle.fill"
                                : tracker.isWorking == false ? "xmark.circle" : "clock"
                        )
                        .foregroundStyle(
                            tracker.isWorking == true ? Theme.Palette.granted : Theme.Palette.onWindowMuted)
                        Text([tracker.host, tracker.note].compactMap(\.self).joined(separator: ": "))
                            .lineLimit(1)
                    }
                }
            }
            if torrent.isPrivate { Text(Strings.torrentsPrivate) }
        }
        .font(Theme.Typeface.note)
    }

    private func row(_ file: TorrentState.File, _ number: Int) -> some View {
        HStack(spacing: Theme.Space.small) {
            VStack(alignment: .leading, spacing: 2) {
                Text((file.path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                    .help(file.path)
                Text("\(Strings.bytes(file.done)) of \(Strings.bytes(file.size))").monospacedDigit()
                    .foregroundStyle(Theme.Palette.onWindowMuted)
            }
            Spacer(minLength: 0)
            Picker(
                Strings.torrentsPriority,
                selection: Binding(
                    get: { file.priority },
                    set: { tool.send(.choose(torrent.hash, files: [number], $0)) })
            ) {
                ForEach(FilePriority.allCases, id: \.self) { Text(Strings.title(of: $0)).tag($0) }
            }
            .labelsHidden().fixedSize().controlSize(.small)
        }
        .opacity(file.priority == .skip ? 0.6 : 1)
    }
}

/// Before the start: which files, and where to.
struct TorrentOffer: View {
    let tool: Torrents
    let source: TorrentSource
    private let files: [TorrentFile]
    @State private var folder: String
    @State private var skipped: Set<Int> = []
    @State private var isInOrder = false

    init(tool: Torrents, source: TorrentSource) {
        self.tool = tool
        self.source = source
        files = source.info.flatMap(TorrentInfo.init)?.files ?? []
        _folder = State(initialValue: tool.target)
    }

    private var size: Int { files.indices.reduce(0) { $0 + (skipped.contains($1) ? 0 : files[$1].size) } }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            Text(source.name).font(Theme.Typeface.heading).lineLimit(2).truncationMode(.middle)
            if files.isEmpty {
                Text(Strings.torrentsNoFiles).foregroundStyle(Theme.Palette.onWindowMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack {
                    Toggle(
                        Strings.torrentsAllFiles,
                        isOn: Binding(
                            get: { skipped.isEmpty },
                            set: { skipped = $0 ? [] : Set(files.indices) }))
                    Spacer()
                    Text(Strings.bytes(size)).monospacedDigit()
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Theme.Space.small) {
                        ForEach(Array(files.enumerated()), id: \.offset) { number, file in
                            HStack {
                                Toggle(
                                    (file.path as NSString).lastPathComponent,
                                    isOn: Binding(
                                        get: { !skipped.contains(number) },
                                        set: {
                                            if $0 { skipped.remove(number) } else { skipped.insert(number) }
                                        })
                                )
                                .lineLimit(1).truncationMode(.middle).help(file.path)
                                Spacer(minLength: Theme.Space.small)
                                Text(Strings.bytes(file.size)).monospacedDigit()
                                    .foregroundStyle(Theme.Palette.onWindowMuted)
                            }
                        }
                    }
                    .padding(Theme.Space.medium)
                }
                .background(Theme.Palette.control, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            }
            HStack {
                Text(Strings.torrentsPlace)
                Text((folder as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(Theme.Palette.onWindowMuted)
                Spacer()
                Button(Strings.chooseFolder) { if let next = FolderPicker.choose() { folder = next } }
            }
            Toggle(isOn: $isInOrder) {
                Text(Strings.torrentsInOrder)
                Text(Strings.torrentsInOrderNote)
            }
            Text(Strings.torrentsLegal).font(Theme.Typeface.note)
                .foregroundStyle(Theme.Palette.onWindowMuted)
            HStack {
                Spacer()
                FilledButton(title: Strings.cancel, kind: .plain) { tool.dropOffer() }
                    .keyboardShortcut(.cancelAction)
                FilledButton(title: Strings.torrentsStart, kind: .primary) {
                    tool.add(source, to: folder, skipped: skipped, isInOrder: isInOrder)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!files.isEmpty && skipped.count == files.count)
            }
        }
        .toggleStyle(.checkbox)
        .font(Theme.Typeface.row)
        .padding([.horizontal, .bottom], Theme.Space.large)
    }
}
