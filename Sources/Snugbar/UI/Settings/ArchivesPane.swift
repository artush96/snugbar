import SnugbarCore
import SwiftUI

struct ArchivesPane: View {
    let store: ConfigStore
    let tools: ToolHost

    private var settings: ArchiveSettings { store.settings.archives }

    var body: some View {
        SettingsForm(pane: .archives) {
            Section {
                SettingSwitch(
                    title: Strings.archivesUse, note: Strings.archivesUseNote,
                    isOn: store.binding(\.archives.isOn))
            }
            if settings.isOn, let tool = tools.archives {
                Section {
                    LabeledContent(Strings.archiveDrop) {
                        Button(Strings.openWindow) { tools.openWindow?(.archives) }
                    }
                }
                Section {
                    ForEach(ArchiveType.allCases, id: \.self) { type in
                        SettingSwitch(
                            title: Strings.title(of: type),
                            isOn: Binding(
                                get: { settings.types.contains(type) },
                                set: { isOn in Task { await tool.setOpens(type, isOn) } }))
                    }
                    if tool.refusedType != nil { Notice(text: Strings.archivesTypeRefused) }
                    SettingSwitch(
                        title: Strings.archivesLookFirst, note: Strings.archivesLookFirstNote,
                        isOn: store.binding(\.archives.looksFirst))
                } header: {
                    Text(Strings.archivesTypes)
                } footer: {
                    FormNote(Strings.archivesTypesNote)
                }
                Section {
                    LabeledContent {
                        if settings.folder != nil {
                            Button(Strings.archivesSame) { store.edit { $0.settings.archives.folder = nil } }
                        }
                        Button(Strings.chooseFolder) {
                            guard let folder = FolderPicker.choose() else { return }
                            store.edit { $0.settings.archives.folder = folder }
                        }
                    } label: {
                        SettingLabel(
                            title: Strings.archivesPlace,
                            note: settings.folder.map { ($0 as NSString).abbreviatingWithTildeInPath }
                                ?? Strings.archivesSame)
                    }
                    SettingSwitch(
                        title: Strings.archivesFolder, note: Strings.archivesFolderNote,
                        isOn: store.binding(\.archives.alwaysMakesFolder))
                    SettingSwitch(title: Strings.archivesShow, isOn: store.binding(\.archives.showsResult))
                    SettingSwitch(
                        title: Strings.archivesTrash, note: Strings.archivesTrashNote,
                        isOn: store.binding(\.archives.trashesArchive))
                } footer: {
                    FormNote(Strings.archivesFooter)
                }
                RemovedList(removed: tool.removed, isWorking: tool.isBusy) { await tool.putBack($0) }
            }
        }
    }
}
