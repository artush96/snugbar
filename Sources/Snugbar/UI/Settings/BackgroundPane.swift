import SnugbarCore
import SwiftUI

struct BackgroundPane: View {
    let store: ConfigStore
    let tools: ToolHost

    private var settings: BackgroundSettings { store.settings.background }

    var body: some View {
        SettingsForm(pane: .background) {
            Section {
                SettingSwitch(
                    title: Strings.backgroundUse, note: Strings.backgroundUseNote,
                    isOn: store.binding(\.background.isOn))
            }
            if settings.isOn, let tool = tools.background {
                BackgroundList(tool: tool, showsTechnicalNames: settings.showsTechnicalNames)
                Section {
                    SettingSwitch(
                        title: Strings.backgroundTell, note: Strings.backgroundTellNote,
                        isOn: store.binding(\.background.tellsNew))
                    SettingSwitch(
                        title: Strings.backgroundTechnical,
                        isOn: store.binding(\.background.showsTechnicalNames))
                    SettingSwitch(
                        title: Strings.backgroundApple, isOn: store.binding(\.background.showsApple))
                    LabeledContent {
                        Button(Strings.openSettings) { Permission.openLoginItems() }
                    } label: {
                        SettingLabel(title: Strings.backgroundMore, note: Strings.backgroundMoreNote)
                    }
                }
                RemovedList(removed: tool.removed, isWorking: tool.isWorking) { await tool.putBack($0) }
            }
        }
        // Also when the switch goes on while this page is open.
        .task(id: tools.background == nil) { await tools.background?.refresh() }
        .onDisappear { tools.background?.leavePage() }
    }
}

/// The programs that start by themselves. On the settings page and in the window of the tool.
struct BackgroundList: View {
    let tool: BackgroundItems
    let showsTechnicalNames: Bool
    @State private var removing: BackgroundItem?

    var body: some View {
        Section {
            if let problem = tool.problem { Notice(text: Strings.text(of: problem)) }
            if tool.isLoading {
                ProgressView(Strings.looking).frame(maxWidth: .infinity)
            } else if tool.shown.isEmpty {
                Text(Strings.backgroundNone)
            }
            ForEach(tool.shown) { row($0) }
        } header: {
            Text(Strings.backgroundList(tool.shown.count))
        } footer: {
            FormNote(Strings.backgroundListNote)
        }
        .alert(
            Strings.backgroundRemoveAsk(removing?.name ?? ""),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { item in
            Button(Strings.moveToTrash) { Task { await tool.remove(item) } }
            Button(Strings.cancel, role: .cancel) {}
        } message: { _ in
            Text(Strings.backgroundRemoveNote)
        }
    }

    private func row(_ item: BackgroundItem) -> some View {
        HStack(spacing: Theme.Space.medium) {
            if let bundleID = item.bundleID {
                AppIcon(bundleID: bundleID, size: Theme.Size.rowIcon)
            } else {
                Image(systemName: "gearshape").frame(width: Theme.Size.rowIcon).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Space.small) {
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                    if item.isNew {
                        Text(Strings.new)
                            .font(Theme.Typeface.caption)
                            .padding(.horizontal, 6)
                            .background(Theme.Palette.control, in: Capsule())
                    }
                }
                Text(Strings.text(of: item.status) + " · " + Strings.when(item))
                    .font(.subheadline)
                    .foregroundStyle(Theme.Palette.onWindowMuted)
                if showsTechnicalNames {
                    Text(item.job?.label ?? item.path)
                        .font(.subheadline.monospaced())
                        .foregroundStyle(Theme.Palette.onWindowMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: Theme.Space.small)
            if item.status.isBroken {
                Image(systemName: "exclamationmark.triangle.fill").accessibilityLabel(Strings.broken)
            }
            if item.canSwitch {
                Toggle(
                    item.name,
                    isOn: Binding(
                        get: { item.status != .off }, set: { isOn in Task { await tool.setOn(item, isOn) } })
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Theme.Palette.switchOn)
                .disabled(tool.isWorking)
            }
            Menu {
                Button(Strings.showInFinder) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: item.path)])
                }
                ForEach(item.job?.logs ?? [], id: \.self) { log in
                    Button(Strings.showLog((log as NSString).lastPathComponent)) {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: log)])
                    }
                }
                if item.canRemove {
                    Button(Strings.moveToTrash + "…") { removing = item }
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(Strings.more(item.name))
        }
    }
}
