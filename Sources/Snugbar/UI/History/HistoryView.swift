import SnugbarCore
import SwiftUI

/// The search field with the buttons for tools and settings, and the list below them.
struct HistoryView: View {
    @Bindable var model: HistoryModel
    @FocusState private var isSearching: Bool
    @State private var drag: Drag?

    var body: some View {
        GlassGroup {
            VStack(spacing: Theme.Space.medium) {
                HStack(spacing: Theme.Space.medium) {
                    searchField
                    if model.picker != nil {
                        roundButton(
                            model.showsTools ? "list.clipboard" : "square.grid.2x2",
                            model.showsTools ? Strings.backToHistory : Strings.tools
                        ) {
                            model.toggleTools()
                        }
                    }
                    roundButton(
                        "slider.horizontal.3", model.showsTools ? Strings.toolsOnOff : Strings.settings
                    ) {
                        model.openSettings()
                    }
                }
                content
                    .frame(maxWidth: .infinity)
                    .modifier(Glass(shape: RoundedRectangle(cornerRadius: Theme.Radius.history)))
            }
        }
        .padding(Theme.Size.shadowRoom)
        .frame(
            width: Theme.Size.historyWindow.width, height: Theme.Size.historyWindow.height, alignment: .top
        )
        .onChange(of: model.openCount, initial: true) { isSearching = true }
        .onChange(of: model.showsTools) { isSearching = true }
        .onChange(of: model.naming) { isSearching = true }
        .onChange(of: model.selection) { announce() }
    }

    @ViewBuilder private var content: some View {
        if let picker = model.picker, picker.isShown {
            ToolPickerView(
                picker: picker, open: { model.onCommand?(.openTool($0)) },
                openAll: { model.onCommand?(.openAllTools) })
        } else {
            results
        }
    }

    /// Of the clips, the tools or the name that is being typed.
    private var text: Binding<String> {
        if let picker = model.picker, picker.isShown { return Bindable(picker).query }
        return model.naming == nil ? $model.query : $model.name
    }

    private var searchField: some View {
        HStack(spacing: Theme.Space.medium) {
            Image(systemName: model.naming == nil ? "magnifyingglass" : "pencil").accessibilityHidden(true)
            TextField("", text: text)
                .textFieldStyle(.plain)
                .focused($isSearching)
                .accessibilityLabel(prompt)
                // macOS draws its own hint too low in a field this large, and cuts off its lower edge.
                .background(alignment: .leading) {
                    if text.wrappedValue.isEmpty {
                        Text(prompt)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.leading, Theme.Size.caretGap)
                            .accessibilityHidden(true)
                    }
                }
        }
        .font(Theme.Typeface.search)
        .padding(.horizontal, Theme.Space.large)
        .frame(height: Theme.Size.historyBar)
        .modifier(Glass(shape: Capsule()))
    }

    private var prompt: String {
        if model.showsTools { return Strings.tools }
        return model.naming == nil ? Strings.historyTitle : Strings.historyNamePrompt
    }

    private func roundButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Theme.Typeface.zoneIcon)
                .imageScale(.small)
                .frame(width: Theme.Size.historyBar, height: Theme.Size.historyBar)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .modifier(Glass(shape: Circle(), isInteractive: true))
        .accessibilityLabel(title)
        .help(title)
    }

    @ViewBuilder private var results: some View {
        if !model.isOn, model.clips.isEmpty {
            message(Strings.historyIntroTitle, Strings.historyIntro) {
                FilledButton(title: Strings.historyTurnOn, kind: .accent) { model.onCommand?(.turnOn) }
            }
        } else if model.clips.isEmpty {
            if !model.hasLoaded {
                Color.clear.frame(height: Theme.Size.historyRow)
            } else if model.isUnreadable {
                message(Strings.historyUnreadableTitle, Strings.historyUnreadable)
            } else if model.filter != .all {
                VStack(spacing: 0) {
                    filters
                    message(
                        Strings.historyNothingFound,
                        model.filter == .pinned && model.query.isEmpty
                            ? Strings.historyNoPins : Strings.historyNothingInFilter
                    ) {
                        FilledButton(title: Strings.historyShowAll, kind: .accent) { model.filter = .all }
                    }
                    if model.canUndo { footer }
                }
            } else if model.canUndo, model.query.isEmpty {
                VStack(spacing: 0) {
                    message(Strings.historyEmptyTitle, Strings.historyEmpty(model.key))
                    footer
                }
            } else if model.query.isEmpty, model.isPaused {
                message(Strings.historyPaused, Strings.historyPausedNote) {
                    FilledButton(title: Strings.historyResume, kind: .accent) { model.onCommand?(.resume) }
                }
            } else if model.query.isEmpty {
                message(
                    model.isDenied ? Strings.historyDeniedTitle : Strings.historyEmptyTitle,
                    model.isDenied ? Strings.historyDenied : Strings.historyEmpty(model.key))
            } else {
                message(Strings.historyNothingFound, Strings.historyNothingFoundNote)
            }
        } else {
            VStack(spacing: 0) {
                filters
                list
                footer
            }
        }
    }

    private var filters: some View {
        HStack(spacing: 0) {
            ForEach(HistoryFilter.allCases, id: \.self) { filter in
                let isOn = filter == model.filter
                Button {
                    model.filter = filter
                } label: {
                    Text(Strings.title(of: filter))
                        .font(Theme.Typeface.label)
                        .padding(.horizontal, Theme.Space.medium)
                        .frame(height: Theme.Size.historyFilter)
                        .contentShape(Capsule())
                }
                .buttonStyle(HoverButtonStyle(shape: Capsule(), isOn: isOn))
                .frame(height: Theme.Size.hitTarget)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.medium)
        .padding(.top, Theme.Space.small)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.clips.enumerated()), id: \.element.id) { index, clip in
                        row(clip, number: index + 1).onAppear { model.showed(clip) }
                    }
                }
                .padding(Theme.Space.small)
            }
            .scrollIndicators(.automatic)
            .frame(
                height: min(
                    CGFloat(model.clips.count) * Theme.Size.historyRow + 2 * Theme.Space.small,
                    Theme.Size.historyList)
            )
            .onChange(of: model.selection) { _, selection in
                if let selection { proxy.scrollTo(selection) }
            }
        }
    }

    private func row(_ clip: Clip, number: Int) -> some View {
        let place = model.marked.firstIndex(of: clip.id)
        return HistoryRow(
            clip: clip, number: number, place: place,
            isSelected: model.marked.isEmpty ? clip.id == model.selection : place != nil, model: model
        )
        .offset(y: shift(of: number - 1))
        .zIndex(number - 1 == drag?.from ? 1 : 0)
        .gesture(reorder(from: number - 1), isEnabled: clip.isPinned)
    }

    // MARK: Moving pins

    private struct Drag {
        let from: Int
        var distance: CGFloat = 0
        var to: Int
    }

    private func reorder(from index: Int) -> some Gesture {
        DragGesture(minimumDistance: Theme.Space.small, coordinateSpace: .global)
            .onChanged { value in
                let rows = Int((value.translation.height / Theme.Size.historyRow).rounded())
                let to = min(max(index + rows, 0), model.pinCount - 1)
                withAnimation(.snappy(duration: 0.15)) {
                    drag = Drag(from: index, distance: value.translation.height, to: to)
                }
            }
            .onEnded { _ in
                if let drag { model.movePin(at: drag.from, to: drag.to) }
                drag = nil
            }
    }

    /// The dragged row follows the pointer, and the others make room for it.
    private func shift(of index: Int) -> CGFloat {
        guard let drag, index < model.pinCount else { return 0 }
        if index == drag.from { return drag.distance }
        if index > drag.from, index <= drag.to { return -Theme.Size.historyRow }
        if index < drag.from, index >= drag.to { return Theme.Size.historyRow }
        return 0
    }

    private var footer: some View {
        HStack(spacing: Theme.Space.large) {
            Text(note).lineLimit(1)
            if model.naming == nil {
                if model.canUndo {
                    footerButton(Strings.historyUndo) { model.undo() }
                } else if model.isPaused {
                    footerButton(Strings.resume) { model.onCommand?(.resume) }
                }
            }
            Spacer(minLength: 0)
            Text(
                model.naming != nil
                    ? Strings.historyNameKeys
                    : model.canPaste
                        ? Strings.historyKeys(returnPastes: model.returnPastes) : Strings.historyKeysCopyOnly
            )
            .lineLimit(1)
            if model.naming == nil {
                if !model.canPaste {
                    footerButton(Strings.allowAccess) { model.onCommand?(.allowAccess) }
                }
                footerButton(Strings.historyActions) {
                    if let window = NSApp.keyWindow { HistoryMenu.show(for: model, in: window) }
                }
            }
        }
        .font(Theme.Typeface.note)
        .foregroundStyle(Theme.Palette.glassMuted)
        .frame(height: Theme.Size.hitTarget)
        .padding(.horizontal, Theme.Space.large)
    }

    private func footerButton(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.Typeface.label)
                .foregroundStyle(.primary)
                .padding(.horizontal, Theme.Space.medium)
                .frame(height: Theme.Size.historyFilter)
                .contentShape(Capsule())
        }
        .buttonStyle(HoverButtonStyle(shape: Capsule()))
    }

    private var note: String {
        if model.missing != nil, model.missing == model.selection { return Strings.historyGone }
        if model.marked.count > 1 { return Strings.historyMarked(model.marked.count) }
        if !model.isSaving { return Strings.historyNotSaved }
        if model.canUndo { return Strings.historyDeleted }
        if !model.isOn { return Strings.historyOff }
        if model.isPaused { return Strings.historyPaused }
        if model.isDenied { return Strings.historyDeniedTitle }
        return ""
    }

    private func message(
        _ title: String, _ text: String, @ViewBuilder button: () -> some View = { EmptyView() }
    ) -> some View {
        VStack(spacing: Theme.Space.medium) {
            Text(title).font(Theme.Typeface.heading)
            Text(text)
                .font(Theme.Typeface.body)
                .foregroundStyle(Theme.Palette.glassMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            button()
        }
        .padding(Theme.Space.extraLarge)
    }

    /// The cursor stays in the search field, so VoiceOver has to be told which row is chosen.
    private func announce() {
        guard let clip = model.selected else { return }
        AccessibilityNotification.Announcement(clip.label).post()
    }
}
