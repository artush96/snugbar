import Foundation
import SnugbarCore
import Testing

@testable import Snugbar

@MainActor
struct ConfigStoreTests {
    private let folder = URL.temporaryDirectory.appending(path: "snugbar-tests-\(UUID().uuidString)")
    private var file: URL { folder.appending(path: "config.json") }

    private func withFolder(_ body: () throws -> Void) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body()
    }

    @Test func firstRunUsesTheStarterAndWritesNothing() throws {
        try withFolder {
            let store = ConfigStore(file: file)
            #expect(store.configuration == .starter)
            #expect(store.problem == nil)
            store.flush()
            #expect(!FileManager.default.fileExists(atPath: file.path()))
        }
    }

    @Test func changesSurviveARestart() throws {
        try withFolder {
            let store = ConfigStore(file: file)
            store.edit { $0.settings.size = .large }
            store.flush()
            #expect(ConfigStore(file: file).configuration == store.configuration)
        }
    }

    @Test func undoNeverChangesTheClipboardSettings() throws {
        try withFolder {
            let store = ConfigStore(file: file)
            store.edit { $0.settings.clipboard.isOn = true }
            #expect(!store.canUndo)
            store.edit { $0.settings.size = .large }
            store.edit { $0.settings.clipboard.isPaused = true }
            store.undo()
            #expect(store.settings.size == .medium)
            #expect(store.settings.clipboard.isOn && store.settings.clipboard.isPaused)
            store.redo()
            #expect(store.settings.size == .large && store.settings.clipboard.isPaused)
        }
    }

    @Test func aDamagedFileIsKeptAside() throws {
        try withFolder {
            try Data("not json".utf8).write(to: file)
            let store = ConfigStore(file: file)
            #expect(store.problem == .restoredStarter)
            #expect(store.configuration == .starter)
            let kept = try FileManager.default.contentsOfDirectory(atPath: folder.path())
            #expect(kept.count == 1 && kept[0].hasPrefix("config-unreadable-"))
        }
    }

    @Test func undoAndRedoGroupTyping() throws {
        try withFolder {
            let store = ConfigStore(file: file)
            let id = store.configuration.layouts[0].id
            for text in ["W", "Wo", "Work"] {
                store.edit(group: "name") { $0.update(id) { $0.name = text } }
            }
            store.edit { $0.settings.tapFeedback = false }
            store.undo()
            #expect(store.settings.tapFeedback)
            #expect(store.configuration.layouts[0].name == "Work")
            store.undo()
            #expect(store.configuration == .starter)
            #expect(!store.canUndo)
            store.redo()
            #expect(store.configuration.layouts[0].name == "Work")
            store.edit { $0.settings.tapFeedback = false }
            #expect(!store.canRedo)
        }
    }

    @Test func aChangeThatChangesNothingIsNotUndoable() throws {
        try withFolder {
            let store = ConfigStore(file: file)
            store.edit { $0.settings.tapFeedback = true }
            #expect(!store.canUndo)
        }
    }

    @Test func anOlderFileGetsTheControlPadOnce() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "config.json")
        let old = #"{"version":1,"layouts":[{"id":"\#(UUID().uuidString)","name":"Mine","zones":[]}]}"#
        try Data(old.utf8).write(to: file)
        let store = ConfigStore(file: file)
        #expect(store.configuration.layouts.map(\.name) == ["Mine", Strings.controlPad])
        // Only new users start with it on.
        #expect(store.configuration.alwaysOnLayout == nil)
        #expect(Configuration.starter.alwaysOnLayout?.name == Strings.controlPad)
        #expect(store.settings.alwaysOn == nil)
        store.flush()
        #expect(ConfigStore(file: file).configuration == store.configuration)
    }
}
