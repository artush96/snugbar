import SnugbarCore
import SwiftUI

/// One window for each tool. A window closes together with its tool.
@MainActor
final class ToolWindows {
    private let store: ConfigStore
    private let tools: ToolHost
    private let openPage: (ToolID) -> Void
    private let allowAccess: () -> Void
    private var windows: [ToolID: ToolWindow] = [:]

    init(
        store: ConfigStore, tools: ToolHost, openPage: @escaping (ToolID) -> Void,
        allowAccess: @escaping () -> Void
    ) {
        self.store = store
        self.tools = tools
        self.openPage = openPage
        self.allowAccess = allowAccess
        follow()
    }

    func open(_ id: ToolID) {
        guard tools.tools[id] != nil else { return }
        // The picture of the camera is a window already, and the mouse has only settings.
        if id == .mirror {
            if tools.mirror?.isOpen == false { tools.mirror?.toggle() }
            return
        }
        guard let size = Self.size(of: id), let content = content(of: id) else { return openPage(id) }
        if let window = windows[id], window.isOpen { return window.bringUp() }
        let window = ToolWindow()
        windows[id] = window
        if id == .stats { tools.stats?.setOpen(true) }
        window.show(
            SettingsPane(id).title, size: size,
            content: ToolFrame(id: id, openSettings: { [openPage] in openPage(id) }, content: content),
            onClose: { [weak self] in self?.closed(id) })
    }

    func close(_ id: ToolID) { windows[id]?.close() }

    func isOpen(_ id: ToolID) -> Bool { windows[id]?.isOpen == true }

    private func closed(_ id: ToolID) {
        windows[id] = nil
        // Nil when the tool itself went off.
        if id == .stats { tools.stats?.setOpen(false) }
        if id == .uninstaller { tools.uninstaller?.windowClosed() }
        if id == .background { tools.background?.leavePage() }
        if id == .archives { tools.archives?.windowClosed() }
        if id == .torrents { tools.torrents?.windowClosed() }
    }

    private func follow() {
        let running = withObservationTracking {
            Set(tools.tools.keys)
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
        for id in windows.keys where !running.contains(id) { close(id) }
    }

    static func size(of id: ToolID) -> CGSize? {
        switch id {
        case .keepAwake, .micMute, .keys: Theme.Size.smallToolWindow
        case .stats: Theme.Size.statsWindow
        case .watch, .uninstaller, .cleaner, .background, .archives, .rules, .torrents: Theme.Size.toolWindow
        case .mirror, .mouse, .notch, .dock: nil
        }
    }

    func content(of id: ToolID) -> AnyView? {
        switch id {
        case .keepAwake: tools.awake.map { AnyView(AwakeWindow(awake: $0)) }
        case .micMute: tools.micMute.map { AnyView(MicWindow(mic: $0, settings: store.settings.mic)) }
        case .watch: tools.watch.map { AnyView(WatchHistoryView(watch: $0)) }
        case .keys:
            tools.keys.map { AnyView(KeysWindow(store: store, keys: $0, allowAccess: allowAccess)) }
        case .uninstaller: tools.uninstaller.map { AnyView(UninstallerWindow(tool: $0)) }
        case .cleaner: tools.cleaner.map { AnyView(CleanerWindow(store: store, cleaner: $0)) }
        case .stats: tools.stats.map { AnyView(StatsCards(stats: $0)) }
        case .background: tools.background.map { AnyView(BackgroundWindow(store: store, tool: $0)) }
        case .archives: tools.archives.map { AnyView(ArchiveView(tool: $0)) }
        case .rules: tools.rules.map { AnyView(RulesWindow(store: store, tool: $0)) }
        case .torrents: tools.torrents.map { AnyView(TorrentsWindow(store: store, tool: $0)) }
        case .mirror, .mouse, .notch, .dock: nil
        }
    }
}

/// The name of the tool and the way to its settings, above what it does.
struct ToolFrame: View {
    let id: ToolID
    let openSettings: () -> Void
    let content: AnyView

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.small) {
                Image(systemName: SettingsPane(id).symbol).accessibilityHidden(true)
                Text(id == .watch ? Strings.watchHistory : SettingsPane(id).title)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Space.medium)
                Button(action: openSettings) {
                    Image(systemName: "slider.horizontal.3")
                        .frame(width: Theme.Size.pill, height: Theme.Size.pill)
                        .contentShape(Circle())
                }
                .buttonStyle(HoverButtonStyle(shape: Circle()))
                .help(Strings.settings(of: SettingsPane(id).title))
                .accessibilityLabel(Strings.settings(of: SettingsPane(id).title))
            }
            .font(Theme.Typeface.heading)
            .padding(.leading, Theme.Size.closeButton)
            .padding(.trailing, Theme.Space.medium)
            .frame(height: Theme.Size.toolHeader)
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

/// A short button for a small window.
struct PillButton: View {
    let title: String
    var isMain = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.Typeface.rowChosen)
                .lineLimit(1)
                .padding(.horizontal, Theme.Space.medium)
                .frame(maxWidth: .infinity, minHeight: Theme.Size.pill)
                .foregroundStyle(isMain ? Theme.Palette.onEmphasis : Theme.Palette.onWindow)
                .background(isMain ? Theme.Palette.emphasis : Theme.Palette.control, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// What is going on now, in large letters.
private struct ToolState: View {
    let title: String
    var note = ""

    var body: some View {
        VStack(spacing: 4) {
            Text(title).font(Theme.Typeface.pageTitle).multilineTextAlignment(.center)
            Text(note).font(Theme.Typeface.row).foregroundStyle(Theme.Palette.onWindowMuted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct AwakeWindow: View {
    let awake: KeepAwake

    var body: some View {
        VStack(spacing: Theme.Space.medium) {
            if awake.isAwake, let end = awake.end {
                TimelineView(.everyMinute) { time in
                    ToolState(
                        title: Strings.timeLeft(from: time.date, to: end), note: Strings.awake(until: end))
                }
            } else if awake.isAwake {
                ToolState(title: Strings.on, note: Strings.awake(awake))
            } else {
                ToolState(
                    title: Strings.off, note: Strings.asleep(awake))
            }
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.small), count: 2),
                spacing: Theme.Space.small
            ) {
                if awake.end != nil {
                    ForEach(AwakeLength.extensions, id: \.self) { length in
                        PillButton(title: Strings.longer(length)) { awake.extend(by: length.seconds ?? 0) }
                    }
                } else {
                    ForEach(AwakeLength.allCases.filter { $0 != .untilOff }, id: \.self) { length in
                        PillButton(title: length.title) { awake.turnOn(for: length) }
                    }
                }
            }
            if awake.isAwake {
                PillButton(title: Strings.awakeTurnOff, isMain: true) { awake.turnOff() }
            } else {
                PillButton(title: AwakeLength.untilOff.title, isMain: true) { awake.turnOn(for: .untilOff) }
            }
        }
        .padding([.horizontal, .bottom], Theme.Space.large)
    }
}

struct MicWindow: View {
    let mic: MicMute
    let settings: MicSettings

    var body: some View {
        VStack(spacing: Theme.Space.medium) {
            ToolState(
                title: mic.isMuted ? Strings.muted : Strings.on,
                note: mic.isMuted ? Strings.micMuted : Strings.micLive)
            if mic.hasFailed { Notice(text: Strings.micFailed) }
            PillButton(title: mic.isMuted ? Strings.micUnmute : Strings.micMute, isMain: true) {
                mic.toggle()
            }
        }
        .padding([.horizontal, .bottom], Theme.Space.large)
    }
}

/// Recording keys starts only on the settings page. Here it can only be stopped.
struct KeysWindow: View {
    let store: ConfigStore
    let keys: ShowKeys
    let allowAccess: () -> Void

    var body: some View {
        VStack(spacing: Theme.Space.medium) {
            ToolState(
                title: keys.isShowing ? Strings.on : Strings.off,
                note: keys.end.map(Strings.keysEnd) ?? Strings.keysPaneNote)
            switch keys.problem {
            case .refused: PillButton(title: Strings.allowAccess + "…", action: allowAccess)
            case .file(let failure): Notice(text: Strings.text(of: failure))
            case .noFolder, nil: EmptyView()
            }
            Toggle(isOn: store.binding(\.keys.showsAll)) {
                Text(Strings.keysAll).frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .tint(Theme.Palette.switchOn)
            .font(Theme.Typeface.row)
            if keys.isRecording {
                PillButton(title: Strings.keysStopRecording) { keys.stopRecording() }
            }
            PillButton(title: keys.isShowing ? Strings.stop : Strings.start, isMain: true) { keys.toggle() }
        }
        .padding([.horizontal, .bottom], Theme.Space.large)
    }
}

struct CleanerWindow: View {
    let store: ConfigStore
    let cleaner: Cleaner

    var body: some View {
        Form {
            CleanerResults(cleaner: cleaner, canLook: !store.settings.cleaner.kinds.isEmpty)
            RemovedList(removed: cleaner.removed, isWorking: cleaner.isWorking) { await cleaner.putBack($0) }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onAppear { cleaner.checkSpace() }
    }
}

struct BackgroundWindow: View {
    let store: ConfigStore
    let tool: BackgroundItems

    var body: some View {
        Form {
            BackgroundList(tool: tool, showsTechnicalNames: store.settings.background.showsTechnicalNames)
            RemovedList(removed: tool.removed, isWorking: tool.isWorking) { await tool.putBack($0) }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .task { await tool.refresh() }
    }
}

/// The installed apps, or the files of the one that was chosen or deleted.
struct UninstallerWindow: View {
    @Bindable var tool: Uninstaller
    @State private var search = ""
    @State private var isTarget = false

    var body: some View {
        Group {
            if tool.review != nil {
                LeftoverView(tool: tool)
            } else if tool.isWorking {
                ProgressView(Strings.looking).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: Theme.Space.medium) {
                    if let outcome = tool.outcome { OutcomeNotice(outcome: outcome) }
                    Segments(
                        title: Strings.uninstaller, values: Uninstaller.List.allCases, selection: $tool.list
                    ) {
                        Text($0 == .installed ? Strings.appsInstalled : Strings.appsGone)
                    }
                    if tool.list == .installed { apps } else { OrphanList(tool: tool) }
                }
                .padding([.horizontal, .bottom], Theme.Space.large)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, !tool.isWorking else { return false }
            return tool.open(path: url.path(percentEncoded: false))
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
        .onAppear { tool.look() }
        // Here and not in the list, which makes room for the progress while files are looked for.
        .alert(
            tool.batch.map(Strings.batchAsk) ?? "",
            isPresented: Binding(get: { tool.batch != nil }, set: { if !$0 { tool.cancelBatch() } }),
            presenting: tool.batch
        ) { batch in
            if !batch.files.isEmpty {
                Button(Strings.moveToTrash) { Task { await tool.remove(batch) } }
            }
            Button(Strings.cancel, role: .cancel) {}
        } message: {
            Text(Strings.batchNote($0))
        }
    }

    private var apps: some View {
        let query = search.trimmingCharacters(in: .whitespaces)
        let apps = query.isEmpty ? tool.apps : tool.apps.filter { $0.name.localizedStandardContains(query) }
        return VStack(alignment: .leading, spacing: Theme.Space.medium) {
            TextBox(title: Strings.findApp, prompt: Strings.findApp, text: $search)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(apps, id: \.path) { app in
                        Button {
                            tool.open(app)
                        } label: {
                            HStack(spacing: Theme.Space.medium) {
                                AppIcon(bundleID: app.bundleID, size: Theme.Size.rowIcon)
                                Text(app.name).font(Theme.Typeface.body).lineLimit(1)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(
                                    Theme.Palette.onWindowMuted)
                            }
                            .padding(.horizontal, Theme.Space.medium)
                            .frame(height: Theme.Size.hitTarget)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(
                            HoverButtonStyle(shape: RoundedRectangle(cornerRadius: Theme.Radius.control))
                        )
                        .accessibilityLabel(Strings.lookAtFiles(of: app.name))
                    }
                }
            }
            Text(Strings.uninstallerDropHere)
                .font(Theme.Typeface.note)
                .foregroundStyle(Theme.Palette.onWindowMuted)
        }
    }
}

/// Deleted apps that left something.
private struct OrphanList: View {
    let tool: Uninstaller

    var body: some View {
        let all = tool.orphans ?? []
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            if tool.isLookingForOrphans, all.isEmpty {
                ProgressView(Strings.looking).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if all.isEmpty {
                Text(Strings.orphansNone)
                    .foregroundStyle(Theme.Palette.onWindowMuted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        group(Strings.orphansLikely, nil, all.filter(\.orphan.isLikely))
                        group(
                            Strings.orphansMaybe, Strings.orphansMaybeNote, all.filter { !$0.orphan.isLikely }
                        )
                    }
                }
            }
            Text(Strings.orphansNote).font(Theme.Typeface.note).foregroundStyle(Theme.Palette.onWindowMuted)
            if !all.isEmpty {
                HStack {
                    Text(Strings.appsChosen(tool.chosenOrphans.count))
                        .font(Theme.Typeface.row)
                        .foregroundStyle(Theme.Palette.onWindowMuted)
                    Spacer()
                    let hasAll = all.allSatisfy { tool.chosenOrphans.contains($0.id) }
                    FilledButton(title: hasAll ? Strings.chooseNoApps : Strings.chooseAllApps, kind: .plain) {
                        tool.choose(orphans: all.map(\.id), !hasAll)
                    }
                    FilledButton(title: Strings.moveToTrash + "…", kind: .primary) {
                        Task { await tool.prepareBatch() }
                    }
                    .disabled(tool.chosenOrphans.isEmpty)
                    .opacity(tool.chosenOrphans.isEmpty ? 0.5 : 1)
                }
            }
        }
        .onAppear { tool.lookForOrphans() }
    }

    @ViewBuilder private func group(_ title: String, _ note: String?, _ apps: [OrphanApp]) -> some View {
        if !apps.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.medium) {
                box(Strings.chooseAll(title), apps.map(\.id))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Theme.Typeface.label).accessibilityAddTraits(.isHeader)
                    if let note {
                        Text(note).font(Theme.Typeface.note).foregroundStyle(Theme.Palette.onWindowMuted)
                    }
                }
            }
            .padding(.horizontal, Theme.Space.medium)
            .padding(.vertical, Theme.Space.small)
            ForEach(apps) { app in
                HStack(spacing: 0) {
                    box(app.name, [app.id]).padding(.leading, Theme.Space.medium)
                    row(app)
                }
            }
        }
    }

    private func box(_ title: String, _ ids: [String]) -> some View {
        Toggle(
            title,
            isOn: Binding(
                get: { ids.allSatisfy(tool.chosenOrphans.contains) }, set: { tool.choose(orphans: ids, $0) })
        )
        .toggleStyle(.checkbox)
        .labelsHidden()
    }

    private func row(_ app: OrphanApp) -> some View {
        Button {
            tool.open(app)
        } label: {
            HStack(spacing: Theme.Space.medium) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).font(Theme.Typeface.body)
                    Text(app.id).font(Theme.Typeface.note).foregroundStyle(Theme.Palette.onWindowMuted)
                }
                .lineLimit(1)
                .truncationMode(.middle)
                Spacer(minLength: Theme.Space.small)
                Image(systemName: "chevron.right").foregroundStyle(Theme.Palette.onWindowMuted)
            }
            .padding(.horizontal, Theme.Space.medium)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(HoverButtonStyle(shape: RoundedRectangle(cornerRadius: Theme.Radius.control)))
        .help(Strings.places(app.orphan.places))
        .accessibilityLabel(Strings.lookAtFiles(of: app.name))
        .accessibilityValue(Strings.places(app.orphan.places))
    }
}
