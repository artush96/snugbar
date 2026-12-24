import Observation
import SwiftUI

/// The tab on screen. Shared, so other windows can open the settings at the right place.
@MainActor
@Observable
final class SettingsPlace {
    enum Tab: CaseIterable { case layouts, clipboard, general }

    var tab: Tab

    init(_ tab: Tab = .layouts) { self.tab = tab }
}

struct SettingsView: View {

    let store: ConfigStore
    let startLayout: UUID
    let setSuspended: @MainActor (Bool) -> Void
    let history: HistoryController
    let place: SettingsPlace

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.small) {
                ForEach(SettingsPlace.Tab.allCases, id: \.self) { item in
                    ChoiceButton(isOn: item == place.tab, fill: Theme.Palette.ink) {
                        place.tab = item
                    } content: {
                        Text(item.title)
                    }
                    .frame(width: 120)
                }
                Spacer()
                if place.tab == .layouts { undoButtons }
            }
            .padding(.horizontal, Theme.Space.large)
            .padding(.vertical, Theme.Space.medium)
            .background(Theme.Palette.quiet)
            if let problem = store.problem {
                Notice(text: problem == .notSaved ? Strings.notSaved : Strings.restoredStarter)
                    .padding([.horizontal, .top], Theme.Space.large)
            }
            switch place.tab {
            case .layouts: LayoutsTab(store: store, startLayout: startLayout, setSuspended: setSuspended)
            case .clipboard: ClipboardTab(store: store, history: history, setSuspended: setSuspended)
            case .general: GeneralTab(store: store)
            }
        }
        .foregroundStyle(Theme.Palette.ink)
        .background(Theme.Palette.window)
        .frame(minWidth: Theme.Size.settingsMinimum.width, minHeight: Theme.Size.settingsMinimum.height)
    }

    private var undoButtons: some View {
        HStack(spacing: Theme.Space.small) {
            ChoiceButton(isOn: false, action: store.undo) {
                Label(Strings.undo, systemImage: "arrow.uturn.backward").labelStyle(.iconOnly)
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(!store.canUndo)
            .opacity(store.canUndo ? 1 : 0.4)
            .help(Strings.undo)
            ChoiceButton(isOn: false, action: store.redo) {
                Label(Strings.redo, systemImage: "arrow.uturn.forward").labelStyle(.iconOnly)
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(!store.canRedo)
            .opacity(store.canRedo ? 1 : 0.4)
            .help(Strings.redo)
        }
        .frame(width: 2 * Theme.Size.hitTarget + Theme.Space.small)
    }
}

extension SettingsPlace.Tab {
    fileprivate var title: String {
        switch self {
        case .layouts: Strings.layoutsTab
        case .clipboard: Strings.clipboardTab
        case .general: Strings.generalTab
        }
    }
}
