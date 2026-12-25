import SnugbarCore
import SwiftUI

/// When the pad appears, and where.
struct PadPane: View {
    let model: PadModel
    let setEnabled: @MainActor (Bool) -> Void

    private var store: ConfigStore { model.store }
    private var settings: AppSettings { store.settings }

    var body: some View {
        SettingsForm(pane: .pad) {
            if model.isEnabled {
                Section { PadPreview(settings: settings) }
            }
            Section {
                SettingSwitch(
                    title: Strings.trackpadPad, note: Strings.trackpadPadNote,
                    isOn: Binding(get: { model.isEnabled }, set: { setEnabled($0) }))
            }
            if model.isEnabled {
                Section {
                    SettingChoice(
                        title: Strings.holdKeyTitle, values: HoldKey.allCases,
                        selection: store.binding(\.holdKey)
                    ) {
                        Text($0.shortTitle).accessibilityLabel($0.title)
                    }
                    alwaysOn
                    SettingChoice(
                        title: Strings.startTitle, values: StartLayout.allCases, isMenu: true,
                        selection: store.binding(\.startLayout)
                    ) {
                        Text($0 == .first ? Strings.startFirst : Strings.startLast)
                    }
                } header: {
                    Text(Strings.showing)
                } footer: {
                    FormNote(settings.holdKey == .function ? Strings.functionNote : Strings.holdKeyNote)
                }
                Section(Strings.onScreen) {
                    SettingChoice(
                        title: Strings.lookTitle, note: settings.look.note, values: PadLook.allCases,
                        selection: store.binding(\.look)
                    ) {
                        Text($0.title)
                    }
                    if settings.look != .nothing {
                        SettingChoice(
                            title: Strings.positionTitle, values: PadPosition.allCases,
                            selection: store.binding(\.position)
                        ) {
                            Text($0.title)
                        }
                        SettingChoice(
                            title: Strings.sizeTitle, values: PadSize.allCases,
                            selection: store.binding(\.size)
                        ) {
                            Text($0.title)
                        }
                    }
                }
            }
        }
    }

    /// Only a control pad leaves the middle free for normal use.
    @ViewBuilder private var alwaysOn: some View {
        let pads = store.configuration.layouts.filter { $0.style == .controls }
        if pads.isEmpty {
            LabeledContent {
                Text(Strings.off)
            } label: {
                SettingLabel(title: Strings.alwaysOn, note: Strings.alwaysOnMissing)
            }
        } else {
            SettingChoice(
                title: Strings.alwaysOn, note: Strings.alwaysOnNote, values: [nil] + pads.map(\.id),
                isMenu: true,
                selection: Binding(
                    get: { store.configuration.alwaysOnLayout?.id },
                    set: { id in store.edit { $0.settings.alwaysOn = id } })
            ) { id in
                Text(pads.first { $0.id == id }?.name ?? Strings.off)
            }
        }
    }
}

struct FormNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Theme.Typeface.note)
            .foregroundStyle(Theme.Palette.onWindowMuted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A small screen with the pad where it will appear.
private struct PadPreview: View {
    let settings: AppSettings

    var body: some View {
        ZStack(alignment: settings.position == .pointer ? .center : .bottom) {
            Theme.Palette.desktop
            if settings.look != .nothing {
                Group {
                    if settings.look == .touched {
                        Image(systemName: "play.fill")
                            .font(.system(size: width / 9))
                            .foregroundStyle(Theme.Palette.ink)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Theme.Palette.accent, in: RoundedRectangle(cornerRadius: 5))
                    } else {
                        ZoneGrid(shape: PadShape(grid: .large), spacing: 2) {
                            ForEach(0..<PadGrid.large.zoneCount, id: \.self) { index in
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(index == 2 ? Theme.Palette.accent : Theme.Palette.zoneRaised)
                            }
                        }
                    }
                }
                .padding(Theme.Space.small / 2)
                .frame(width: width, height: width * shape.height / shape.width)
                .background(Theme.Palette.pad, in: RoundedRectangle(cornerRadius: Theme.Space.small))
                .padding(.bottom, settings.position == .bottom ? Theme.Space.small : 0)
                .offset(x: settings.position == .pointer ? width / 2 + Theme.Space.large : 0)
            }
            Image(systemName: "cursorarrow")
                .foregroundStyle(.white)
                .shadow(radius: 1)
                .frame(maxHeight: .infinity)
                .offset(x: settings.position == .pointer ? 0 : Theme.Size.preview)
        }
        .overlay(alignment: .bottomLeading) {
            Text(Strings.holdHint(settings.holdKey.shortTitle))
                .font(Theme.Typeface.rowChosen)
                .foregroundStyle(Theme.Palette.ink)
                .padding(.horizontal, Theme.Space.small)
                .padding(.vertical, Theme.Space.small / 2)
                .background(.white.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Space.small))
                .padding(Theme.Space.medium)
        }
        .frame(height: Theme.Size.preview)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Space.small))
        .animation(.snappy(duration: 0.25), value: settings)
        .accessibilityHidden(true)
    }

    private var shape: CGSize { settings.look == .touched ? Theme.Size.touched : Theme.Size.pad }

    /// The single button is larger here than it really is, so it can still be seen.
    private var width: CGFloat {
        let full: CGFloat =
            switch settings.size {
            case .small: 100
            case .medium: 134
            case .large: 168
            }
        return settings.look == .touched ? full / 2 : full
    }
}

extension HoldKey {
    fileprivate var shortTitle: String {
        switch self {
        case .rightCommand, .rightOption: "\(Strings.right) \(mark)"
        case .leftControl: "\(Strings.left) \(mark)"
        case .function: mark
        }
    }
}

extension PadLook {
    fileprivate var title: String {
        switch self {
        case .full: Strings.lookFull
        case .touched: Strings.lookTouched
        case .nothing: Strings.lookNothing
        }
    }

    fileprivate var note: String {
        switch self {
        case .full: Strings.lookFullNote
        case .touched: Strings.lookTouchedNote
        case .nothing: Strings.lookNothingNote
        }
    }
}

extension PadPosition {
    fileprivate var title: String {
        switch self {
        case .bottom: Strings.bottom
        case .pointer: Strings.besidePointer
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
