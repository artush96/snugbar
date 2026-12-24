import SnugbarCore
import SwiftUI

/// What swipes and slides do while the pad is on.
struct GesturesPane: View {
    let store: ConfigStore

    private var settings: AppSettings { store.settings }

    var body: some View {
        SettingsForm(pane: .gestures) {
            Section { GesturePreview(settings: settings) }
            Section {
                SettingChoice(
                    title: Strings.swipeTitle, values: SwipeSettings.Axis.allCases, isMenu: true,
                    selection: store.binding(\.swipe.axis)
                ) {
                    Text($0.title)
                }
                if settings.swipe.axis != .off {
                    SettingSwitch(
                        title: Strings.reverse,
                        note: settings.swipe.isReversed ? Strings.swipeNoteReversed : Strings.swipeNote,
                        isOn: store.binding(\.swipe.isReversed))
                    SettingSwitch(
                        title: Strings.loop, note: Strings.loopNote, isOn: store.binding(\.swipe.loops))
                }
            } header: {
                Text(Strings.swipeSection)
            }
            Section {
                edge(Strings.leftEdge, \.leftEdge)
                edge(Strings.rightEdge, \.rightEdge)
            } header: {
                Text(Strings.edgesTitle)
            } footer: {
                FormNote(Strings.edgesNote)
            }
            Section {
                SettingSwitch(
                    title: Strings.tapFeedback, note: Strings.tapFeedbackNote,
                    isOn: store.binding(\.tapFeedback))
            }
        }
    }

    private func edge(
        _ title: String, _ path: WritableKeyPath<AppSettings, EdgeSlider> & Sendable
    ) -> some View {
        SettingChoice(
            title: title, values: EdgeSlider.allCases, isMenu: true, selection: store.binding(path)
        ) {
            Text($0.title)
        }
    }
}

/// The trackpad with its edges, and the ways a swipe can go.
private struct GesturePreview: View {
    let settings: AppSettings

    var body: some View {
        HStack(spacing: Theme.Space.large) {
            name(settings.leftEdge, alignment: .trailing)
            HStack {
                bar(settings.leftEdge)
                Spacer()
                arrows
                Spacer()
                bar(settings.rightEdge)
            }
            .padding(Theme.Space.small)
            .frame(width: Theme.Size.preview * 1.3, height: Theme.Size.preview * 0.77)
            .background(Theme.Palette.trackpad, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            name(settings.rightEdge, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var arrows: some View {
        let symbol: String? =
            switch settings.swipe.axis {
            case .both: "arrow.up.and.down.and.arrow.left.and.right"
            case .horizontal: "arrow.left.and.right"
            case .vertical: "arrow.up.and.down"
            case .off: nil
            }
        if let symbol { Image(systemName: symbol).font(Theme.Typeface.zoneIcon) }
    }

    private func bar(_ slider: EdgeSlider) -> some View {
        Capsule()
            .fill(slider == .off ? Theme.Palette.fieldEdge : Theme.Palette.accent)
            .frame(width: Theme.Space.small)
    }

    private func name(_ slider: EdgeSlider, alignment: Alignment) -> some View {
        Text(slider.title).font(Theme.Typeface.rowChosen)
            .frame(maxWidth: .infinity, alignment: alignment)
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
