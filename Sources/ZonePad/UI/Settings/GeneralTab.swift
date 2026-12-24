import SwiftUI
import ZonePadCore

struct GeneralTab: View {
    let store: ConfigStore
    @State private var login = LoginItem.state
    @State private var loginFailed = false

    private var settings: AppSettings { store.settings }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.extraLarge) {
                choices(
                    Strings.holdKeyTitle, HoldKey.allCases, \.holdKey,
                    note: settings.holdKey == .function ? Strings.functionNote : Strings.holdKeyNote
                ) { key in
                    VStack(spacing: Theme.Space.small) {
                        Text(key.mark).font(Theme.Typeface.title)
                        Text(key.title)
                    }
                    .padding(.vertical, Theme.Space.medium)
                }
                VStack(alignment: .leading, spacing: Theme.Space.medium) {
                    choices(
                        Strings.swipeTitle, SwipeSettings.Axis.allCases, \.swipe.axis,
                        note: settings.swipe.isReversed ? Strings.swipeNoteReversed : Strings.swipeNote
                    ) { Text($0.title) }
                    if settings.swipe.axis != .off {
                        toggle(Strings.reverse, Strings.reverseNote, \.swipe.isReversed)
                        toggle(Strings.loop, Strings.loopNote, \.swipe.loops)
                    }
                }
                VStack(alignment: .leading, spacing: Theme.Space.medium) {
                    Text(Strings.edgesTitle).font(Theme.Typeface.heading)
                    edgeRow(Strings.leftEdge, \.leftEdge)
                    edgeRow(Strings.rightEdge, \.rightEdge)
                    Text(Strings.edgesNote)
                        .font(Theme.Typeface.note)
                        .foregroundStyle(Theme.Palette.onWindowMuted)
                }
                choices(Strings.startTitle, StartLayout.allCases, \.startLayout) {
                    Text($0 == .first ? Strings.startFirst : Strings.startLast)
                }
                choices(Strings.menuIconTitle, MenuIcon.allCases, \.menuIcon) { icon in
                    Image(systemName: icon.symbol).font(Theme.Typeface.smallIcon)
                        .accessibilityLabel(Strings.title(of: icon))
                }
                choices(Strings.positionTitle, PadPosition.allCases, \.position) { Text($0.title) }
                if settings.position != .hidden {
                    choices(Strings.sizeTitle, PadSize.allCases, \.size) { Text($0.title) }
                }
                VStack(alignment: .leading, spacing: Theme.Space.medium) {
                    Text(Strings.behaviour).font(Theme.Typeface.heading)
                    toggle(Strings.tapFeedback, Strings.tapFeedbackNote, \.tapFeedback)
                    loginRow
                }
            }
            .padding(Theme.Space.extraLarge)
            .frame(maxWidth: Theme.Size.generalWidth)
            .frame(maxWidth: .infinity)
        }
        .onAppear { login = LoginItem.state }
    }

    private func choices<Value: Hashable>(
        _ title: String, _ values: [Value], _ path: WritableKeyPath<AppSettings, Value> & Sendable,
        note: String? = nil, @ViewBuilder label: @escaping (Value) -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            Text(title).font(Theme.Typeface.heading)
            HStack(spacing: Theme.Space.small) {
                ForEach(values, id: \.self) { value in
                    ChoiceButton(isOn: settings[keyPath: path] == value) {
                        store.edit { $0.settings[keyPath: path] = value }
                    } content: {
                        label(value)
                    }
                }
            }
            if let note { Text(note).font(Theme.Typeface.note).foregroundStyle(Theme.Palette.onWindowMuted) }
        }
    }

    private func edgeRow(
        _ title: String, _ path: WritableKeyPath<AppSettings, EdgeSlider> & Sendable
    ) -> some View {
        HStack(spacing: Theme.Space.small) {
            Text(title).font(Theme.Typeface.label).frame(width: Theme.Size.rowTitle, alignment: .leading)
            ForEach(EdgeSlider.allCases, id: \.self) { slider in
                ChoiceButton(isOn: settings[keyPath: path] == slider) {
                    store.edit { $0.settings[keyPath: path] = slider }
                } content: {
                    Text(slider.title)
                }
                .accessibilityLabel("\(title), \(slider.title)")
            }
        }
    }

    private func toggle(
        _ title: String, _ note: String, _ path: WritableKeyPath<AppSettings, Bool> & Sendable
    ) -> some View {
        SwitchRow(
            title: title, note: note,
            isOn: Binding(
                get: { settings[keyPath: path] },
                set: { value in store.edit { $0.settings[keyPath: path] = value } }))
    }

    @ViewBuilder private var loginRow: some View {
        SwitchRow(
            title: Strings.openAtLogin, note: Strings.openAtLoginNote,
            isOn: Binding(
                get: { login != .off },
                set: { isOn in
                    do {
                        try LoginItem.set(isOn)
                        loginFailed = false
                    } catch {
                        Log.config.error("Login item: \(error.localizedDescription, privacy: .public)")
                        loginFailed = true
                    }
                    login = LoginItem.state
                }))
        if login == .needsApproval {
            HStack {
                Notice(text: Strings.loginApproval)
                FilledButton(
                    title: Strings.openLoginItems, kind: .primary, action: LoginItem.openSystemSettings)
            }
        } else if loginFailed {
            Notice(text: Strings.loginFailed)
        }
    }
}

struct SwitchRow: View {
    let title: String
    let note: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: Theme.Space.small / 2) {
                Text(title).font(Theme.Typeface.label)
                Text(note).font(Theme.Typeface.note).foregroundStyle(Theme.Palette.onWindowMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .tint(Theme.Palette.ink)
        .frame(minHeight: Theme.Size.hitTarget)
    }
}

extension SwipeSettings.Axis {
    fileprivate var title: String {
        switch self {
        case .both: Strings.both
        case .horizontal: Strings.horizontal
        case .vertical: Strings.vertical
        case .off: Strings.off
        }
    }
}

extension PadPosition {
    fileprivate var title: String {
        switch self {
        case .bottom: Strings.bottom
        case .pointer: Strings.besidePointer
        case .hidden: Strings.hidden
        }
    }
}

extension PadSize {
    fileprivate var title: String {
        switch self {
        case .small: Strings.small
        case .medium: Strings.medium
        case .large: Strings.large
        }
    }
}
