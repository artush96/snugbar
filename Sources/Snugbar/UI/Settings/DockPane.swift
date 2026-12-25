import SnugbarCore
import SwiftUI

struct DockPane: View {
    let store: ConfigStore
    let tools: ToolHost

    private var settings: DockSettings { store.settings.dock }

    var body: some View {
        SettingsForm(pane: .dock) {
            Section {
                SettingSwitch(
                    title: Strings.dockUse, note: Strings.dockUseNote, isOn: store.binding(\.dock.isOn))
            }
            if settings.isOn { options }
        }
    }

    @ViewBuilder private var options: some View {
        Section {
            SettingSwitch(
                title: Strings.dockHideApple, note: Strings.dockHideAppleNote,
                isOn: store.binding(\.dock.hidesAppleDock))
            if tools.dock?.hasFailed == true { Notice(text: Strings.dockHideFailed) }
        } footer: {
            FormNote(Strings.dockEscape)
        }
        Section {
            SettingChoice(
                title: Strings.dockSide, values: DockSide.allCases, selection: store.binding(\.dock.side)
            ) { Text(Strings.title(of: $0)) }
            SettingChoice(
                title: Strings.dockScreens, note: Strings.dockScreensNote, values: DockScreens.allCases,
                selection: store.binding(\.dock.screens)
            ) { Text(Strings.title(of: $0)) }
            SettingChoice(
                title: Strings.dockHiding, note: Strings.dockHidingNote, values: DockHiding.allCases,
                isMenu: true, selection: store.binding(\.dock.hiding)
            ) { Text(Strings.title(of: $0)) }
            SettingChoice(
                title: Strings.dockHover, values: DockHover.allCases, selection: store.binding(\.dock.hover)
            ) { Text(Strings.title(of: $0)) }
            Slider(value: store.binding(\.dock.size), in: DockSettings.sizes) { Text(Strings.dockSize) }
            SettingSwitch(
                title: Strings.dockBadges, note: Strings.dockBadgesNote,
                isOn: store.binding(\.dock.showsBadges))
        }
        Section {
            SettingSwitch(
                title: Strings.dockPreviews, note: Strings.dockPreviewsNote,
                isOn: store.binding(\.dock.showsPreviews))
            if settings.showsPreviews {
                LabeledContent {
                    if tools.dock?.canTakePictures == true {
                        Text(Strings.dockPicturesOn)
                    } else {
                        Button(Strings.dockPicturesAllow) { Permission.requestScreen() }
                    }
                } label: {
                    SettingLabel(title: Strings.dockPictures, note: Strings.dockPicturesNote)
                }
            }
            SettingSwitch(
                title: Strings.dockShowMinimised, note: Strings.dockShowMinimisedNote,
                isOn: store.binding(\.dock.showsMinimized))
        }
        Section {
            LabeledContent {
                Menu(Strings.dockAdd) {
                    Button(Strings.dockSplit) { tools.dock?.add(DockItem(.split)) }
                    Button(Strings.dockSpace) { tools.dock?.add(DockItem(.space)) }
                    Button(Strings.dockLine) { tools.dock?.add(DockItem(.line)) }
                    Section(Strings.dockWidgets) {
                        ForEach(missing, id: \.self) { widget in
                            Button(Strings.title(of: widget)) {
                                tools.dock?.add(DockItem(.widget, widget: widget))
                            }
                        }
                    }
                }
                .fixedSize()
            } label: {
                SettingLabel(title: Strings.dockAddTitle, note: Strings.dockAddNote)
            }
            LabeledContent {
                Button(Strings.dockRead) { tools.dock?.readAppleDock() }
            } label: {
                SettingLabel(title: Strings.dockReadAgain, note: Strings.dockReadNote)
            }
        }
        Section {
            ForEach(Array((settings.items ?? []).enumerated()), id: \.offset) { place, item in
                row(item, at: place)
            }
        } header: {
            Text(Strings.dockItems)
        } footer: {
            FormNote(Strings.dockItemsNote)
        }
    }

    private var missing: [DockWidget] {
        DockWidget.allCases.filter { widget in settings.items?.contains { $0.widget == widget } != true }
    }

    private func row(_ item: DockItem, at place: Int) -> some View {
        let name = Strings.name(of: item)
        let needed = item.widget?.tool.flatMap { store.settings.isOn($0) ? nil : $0 }
        return HStack(spacing: Theme.Space.medium) {
            picture(item).frame(width: Theme.Size.rowIcon, height: Theme.Size.rowIcon).accessibilityHidden(
                true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).lineLimit(1).truncationMode(.middle)
                if let needed {
                    Text(Strings.dockNeeds(needed)).font(.subheadline).foregroundStyle(
                        Theme.Palette.onWindowMuted)
                }
            }
            Spacer(minLength: Theme.Space.small)
            if item.kind == .folder { folderMenu(item.folder ?? DockFolder(), at: place, name) }
            if !item.kind.isGap {
                Picker(
                    "\(Strings.dockSpot) \(name)",
                    selection: Binding(get: { item.spot }, set: { tools.dock?.show(at: place, in: $0) })
                ) {
                    ForEach(DockSpot.allCases, id: \.self) { Text(Strings.title(of: $0)).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            button("\(Strings.moveUp) \(name)", "chevron.up") { tools.dock?.move(from: place, to: place - 1) }
                .disabled(place == 0)
            button("\(Strings.moveDown) \(name)", "chevron.down") {
                tools.dock?.move(from: place, to: place + 2)
            }
            .disabled(place == (settings.items?.count ?? 0) - 1)
            button("\(Strings.remove) \(name)", "minus.circle") { tools.dock?.remove(at: place) }
                .opacity(item.canGo ? 1 : 0).disabled(!item.canGo)
        }
    }

    private func button(_ title: String, _ symbol: String, _ act: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: act).labelStyle(.iconOnly).buttonStyle(.borderless).help(
            title)
    }

    @ViewBuilder private func picture(_ item: DockItem) -> some View {
        switch item.kind {
        case .app, .folder: Image(nsImage: NSWorkspace.shared.icon(forFile: item.path)).resizable()
        case .trash: Image(systemName: "trash")
        case .space: Image(systemName: "arrow.left.and.right")
        case .line: Image(systemName: "line.diagonal").rotationEffect(.degrees(-45))
        case .split: Image(systemName: "rectangle.split.2x1")
        case .widget: Image(systemName: item.widget?.symbol ?? "square")
        }
    }

    private func folderMenu(_ look: DockFolder, at place: Int, _ name: String) -> some View {
        func pick<Value: Hashable>(
            _ title: String, _ values: [Value], _ path: WritableKeyPath<DockFolder, Value>,
            _ text: @escaping (Value) -> String
        ) -> some View {
            Picker(
                title,
                selection: Binding(
                    get: { look[keyPath: path] },
                    set: { value in
                        tools.dock?.change(place) {
                            var look = look
                            look[keyPath: path] = value
                            $0.folder = look
                        }
                    })
            ) {
                ForEach(values, id: \.self) { Text(text($0)).tag($0) }
            }
        }
        return Menu {
            pick(Strings.dockSort, DockFolder.Order.allCases, \.order, Strings.title(of:))
            pick(Strings.dockDisplay, [false, true], \.isStack, Strings.dockStack(_:))
            pick(Strings.dockView, DockFolder.View.allCases, \.view, Strings.title(of:))
        } label: {
            Text(Strings.title(of: look.view))
        }
        .fixedSize()
        .accessibilityLabel("\(Strings.dockView) \(name)")
    }
}

extension DockWidget {
    var symbol: String {
        switch self {
        case .clock: "clock"
        case .battery: "battery.75percent"
        case .activity: "cpu"
        case .timer: "timer"
        case .awake: "cup.and.saucer"
        case .microphone: "mic"
        case .mirror: "person.crop.square"
        case .meeting: "calendar"
        case .notes: "note.text"
        case .copies: "list.clipboard"
        case .network: "arrow.up.arrow.down"
        case .storage: "internaldrive"
        }
    }
}

extension Strings {
    @MainActor
    static func name(of item: DockItem) -> String {
        switch item.kind {
        case .app, .folder:
            let name = FileManager.default.displayName(atPath: item.path)
            return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
        case .trash: return dockTrash
        case .space: return dockSpace
        case .line: return dockLine
        case .split: return dockSplit
        case .widget: return item.widget.map(title(of:)) ?? ""
        }
    }
}
