import SwiftUI

struct SettingsView: View {
    enum Tab: CaseIterable { case layouts, general }

    let store: ConfigStore
    let startLayout: UUID
    let setSuspended: @MainActor (Bool) -> Void
    @State var tab = Tab.layouts

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.small) {
                ForEach(Tab.allCases, id: \.self) { item in
                    ChoiceButton(isOn: item == tab, fill: Theme.Palette.ink) {
                        tab = item
                    } content: {
                        Text(item == .layouts ? Strings.layoutsTab : Strings.generalTab)
                    }
                    .frame(width: 120)
                }
                Spacer()
                if tab == .layouts { undoButtons }
            }
            .padding(.horizontal, Theme.Space.large)
            .padding(.vertical, Theme.Space.medium)
            .background(Theme.Palette.quiet)
            if let problem = store.problem {
                Notice(text: problem == .notSaved ? Strings.notSaved : Strings.restoredStarter)
                    .padding([.horizontal, .top], Theme.Space.large)
            }
            switch tab {
            case .layouts: LayoutsTab(store: store, startLayout: startLayout, setSuspended: setSuspended)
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
