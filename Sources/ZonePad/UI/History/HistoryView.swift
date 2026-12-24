import SwiftUI
import ZonePadCore

/// The search field with the settings button, and the list below them.
struct HistoryView: View {
    @Bindable var model: HistoryModel
    @FocusState private var isSearching: Bool

    var body: some View {
        GlassGroup {
            VStack(spacing: Theme.Space.medium) {
                HStack(spacing: Theme.Space.medium) {
                    searchField
                    settingsButton
                }
                results
                    .frame(maxWidth: .infinity)
                    .modifier(Glass(shape: RoundedRectangle(cornerRadius: Theme.Radius.history)))
            }
        }
        .padding(Theme.Size.shadowRoom)
        .frame(
            width: Theme.Size.historyWindow.width, height: Theme.Size.historyWindow.height, alignment: .top
        )
        .onChange(of: model.openCount, initial: true) { isSearching = true }
        .onChange(of: model.naming) { isSearching = true }
        .onChange(of: model.selection) { announce() }
    }

    private var searchField: some View {
        HStack(spacing: Theme.Space.medium) {
            Image(systemName: model.naming == nil ? "magnifyingglass" : "pencil").accessibilityHidden(true)
            TextField(
                model.naming == nil ? Strings.historyTitle : Strings.historyNamePrompt,
                text: model.naming == nil ? $model.query : $model.name
            )
            .textFieldStyle(.plain)
            .focused($isSearching)
        }
        .font(Theme.Typeface.search)
        .padding(.horizontal, Theme.Space.large)
        .frame(height: Theme.Size.historyBar)
        .modifier(Glass(shape: Capsule()))
    }

    private var settingsButton: some View {
        Button {
            model.onCommand?(.openSettings)
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(Theme.Typeface.zoneIcon)
                .imageScale(.small)
                .frame(width: Theme.Size.historyBar, height: Theme.Size.historyBar)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .modifier(Glass(shape: Circle(), isInteractive: true))
        .accessibilityLabel(Strings.settings)
        .help(Strings.settings)
    }

    @ViewBuilder private var results: some View {
        if !model.isOn, model.clips.isEmpty {
            message(Strings.historyIntroTitle, Strings.historyIntro) {
                FilledButton(title: Strings.historyTurnOn, kind: .accent) { model.onCommand?(.turnOn) }
            }
        } else if model.clips.isEmpty {
            if !model.hasLoaded {
                Color.clear.frame(height: Theme.Size.historyRow)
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
                        .background(isOn ? Theme.Palette.glassSelection : .clear, in: Capsule())
                        .frame(height: Theme.Size.hitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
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
        let isSelected = model.marked.isEmpty ? clip.id == model.selection : place != nil
        return Button {
            click(clip)
        } label: {
            HStack(spacing: Theme.Space.medium) {
                ClipPicture(clip: clip)
                if !clip.name.isEmpty {
                    Text(clip.name).font(Theme.Typeface.label).lineLimit(1).layoutPriority(1)
                }
                Text(clip.title)
                    .font(Theme.Typeface.body)
                    .foregroundStyle(clip.name.isEmpty ? Color.primary : Theme.Palette.glassMuted)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if !clip.excerpt.isEmpty {
                    Text(clip.excerpt)
                        .font(Theme.Typeface.note)
                        .foregroundStyle(Theme.Palette.glassMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if clip.size > 0 {
                    Text(clip.size.formatted(.byteCount(style: .file)))
                        .font(Theme.Typeface.note.monospacedDigit())
                        .foregroundStyle(Theme.Palette.glassMuted)
                }
                if clip.isPinned {
                    Image(systemName: "pin.fill")
                        .font(Theme.Typeface.note)
                        .foregroundStyle(Theme.Palette.glassMuted)
                        .accessibilityLabel(Strings.historyPinned)
                }
                hint(place: place, number: number)
            }
            .padding(.horizontal, Theme.Space.medium)
            .frame(height: Theme.Size.historyRow)
            .background(
                isSelected ? Theme.Palette.glassSelection : .clear,
                in: RoundedRectangle(cornerRadius: Theme.Radius.historyRow)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(RowAnchor(clip: clip, model: model).accessibilityHidden(true))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The row's key, or its place among the rows chosen together.
    @ViewBuilder private func hint(place: Int?, number: Int) -> some View {
        Group {
            if let place {
                Text((place + 1).formatted())
                    .foregroundStyle(Theme.Palette.ink)
                    .padding(.horizontal, Theme.Space.small)
                    .background(Theme.Palette.accent, in: Capsule())
            } else if number <= 9 {
                Text("⌘\(number)").foregroundStyle(Theme.Palette.glassMuted)
            }
        }
        .font(Theme.Typeface.note.monospacedDigit())
        .frame(width: Theme.Size.historyHint, alignment: .trailing)
    }

    private func click(_ clip: Clip) {
        let keys = NSEvent.modifierFlags
        if keys.contains(.command) {
            model.toggle(clip)
        } else if keys.contains(.shift) {
            model.extend(to: clip)
        } else {
            model.use(clip)
        }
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
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
