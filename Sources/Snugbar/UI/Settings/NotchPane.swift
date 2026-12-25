import SnugbarCore
import SwiftUI

struct NotchPane: View {
    let store: ConfigStore
    let tools: ToolHost

    private var settings: NotchSettings { store.settings.notch }

    var body: some View {
        SettingsForm(pane: .notch) {
            Section {
                SettingSwitch(
                    title: Strings.notchUse, note: Strings.notchUseNote, isOn: store.binding(\.notch.isOn))
                if settings.isOn, tools.notch?.hasPlace == false { Notice(text: Strings.notchNoPlace) }
            }
            if settings.isOn { options }
        }
    }

    @ViewBuilder private var options: some View {
        Section {
            SettingSwitch(
                title: Strings.notchResting, note: Strings.notchRestingNote,
                isOn: store.binding(\.notch.opensByResting))
        }
        Section {
            ForEach(settings.cards + NotchCard.allCases.filter { !settings.cards.contains($0) }, id: \.self) {
                row($0)
            }
        } header: {
            Text(Strings.notchCards)
        } footer: {
            FormNote(Strings.notchCardsNote)
        }
        Section {
            ForEach(NotchSign.allCases, id: \.self) { sign in
                SettingSwitch(
                    title: Strings.title(of: sign),
                    isOn: Binding(
                        get: { settings.signs.contains(sign) },
                        set: { isOn in
                            store.edit {
                                if isOn {
                                    $0.settings.notch.signs.insert(sign)
                                } else {
                                    $0.settings.notch.signs.remove(sign)
                                }
                            }
                        }))
            }
        } header: {
            Text(Strings.notchSigns)
        } footer: {
            FormNote(Strings.notchSignsNote)
        }
        Section {
            SettingSwitch(title: Strings.notchOthers, isOn: store.binding(\.notch.showsOnOthers))
            SettingSwitch(title: Strings.notchFullScreen, isOn: store.binding(\.notch.hidesInFullScreen))
            SettingSwitch(title: Strings.notchScreenshots, isOn: store.binding(\.notch.hidesInScreenshots))
            SettingChoice(
                title: Strings.notchAge, values: NotchSettings.ages, isMenu: true,
                selection: store.binding(\.notch.emptiesShelfAfter)
            ) {
                Text(Strings.shelfAge($0))
            }
        } footer: {
            FormNote(Strings.notchFooter)
        }
    }

    private func row(_ card: NotchCard) -> some View {
        let place = settings.cards.firstIndex(of: card)
        return HStack(spacing: Theme.Space.medium) {
            Image(systemName: card.symbol).frame(width: Theme.Size.rowIcon).accessibilityHidden(true)
            Text(Strings.title(of: card))
            Spacer()
            if let place {
                move(card, from: place, by: -1, Strings.moveUp, "chevron.up").disabled(place == 0)
                move(card, from: place, by: 1, Strings.moveDown, "chevron.down")
                    .disabled(place == settings.cards.count - 1)
            }
            Toggle(
                Strings.title(of: card),
                isOn: Binding(
                    get: { place != nil },
                    set: { isOn in
                        store.edit {
                            $0.settings.notch.cards.removeAll { $0 == card }
                            if isOn { $0.settings.notch.cards.append(card) }
                        }
                    })
            )
            .labelsHidden()
            .tint(Theme.Palette.switchOn)
            // Without any card there is nothing to open.
            .disabled(settings.cards == [card])
        }
    }

    private func move(
        _ card: NotchCard, from place: Int, by step: Int, _ title: String, _ symbol: String
    ) -> some View {
        Button("\(title) \(Strings.title(of: card))", systemImage: symbol) {
            store.edit {
                guard $0.settings.notch.cards.indices.contains(place + step) else { return }
                $0.settings.notch.cards.swapAt(place, place + step)
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }
}
