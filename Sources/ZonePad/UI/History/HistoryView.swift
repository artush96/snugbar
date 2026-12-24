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
        .onChange(of: model.selection) { announce() }
    }

    private var searchField: some View {
        HStack(spacing: Theme.Space.medium) {
            Image(systemName: "magnifyingglass").accessibilityHidden(true)
            TextField(Strings.historyTitle, text: $model.query)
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
                list
                footer
            }
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.clips) { clip in
                        row(clip).onAppear { model.showed(clip) }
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

    private func row(_ clip: Clip) -> some View {
        let isSelected = clip.id == model.selection
        return Button {
            model.use(clip)
        } label: {
            HStack(spacing: Theme.Space.medium) {
                ClipPicture(clip: clip)
                Text(clip.title).font(Theme.Typeface.body).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                if clip.size > 0 {
                    Text(clip.size.formatted(.byteCount(style: .file)))
                        .font(Theme.Typeface.note.monospacedDigit())
                        .foregroundStyle(Theme.Palette.glassMuted)
                }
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
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var footer: some View {
        HStack(spacing: Theme.Space.large) {
            Text(note).lineLimit(1)
            if model.isPaused { footerButton(Strings.resume, .resume) }
            Spacer(minLength: 0)
            Text(
                model.canPaste
                    ? Strings.historyKeys(returnPastes: model.returnPastes) : Strings.historyKeysCopyOnly
            )
            .lineLimit(1)
            if !model.canPaste { footerButton(Strings.allowAccess, .allowAccess) }
        }
        .font(Theme.Typeface.note)
        .foregroundStyle(Theme.Palette.glassMuted)
        .frame(height: Theme.Size.hitTarget)
        .padding(.horizontal, Theme.Space.large)
    }

    private func footerButton(_ title: String, _ command: HistoryModel.Command) -> some View {
        Button {
            model.onCommand?(command)
        } label: {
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
        if !model.isSaving { return Strings.historyNotSaved }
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
        guard let clip = model.clips.first(where: { $0.id == model.selection }) else { return }
        AccessibilityNotification.Announcement(clip.title).post()
    }
}
