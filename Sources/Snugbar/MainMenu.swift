import AppKit

/// The menu of an app without a visible menu bar. It makes shortcuts such as ⌘C, ⌘V and ⌘W work in our windows.
@MainActor
enum MainMenu {
    static func make(openSettings: @escaping () -> Void) -> NSMenu {
        let main = NSMenu()
        add(
            [
                ActionItem(Strings.settingsMenu, key: ",", openSettings),
                item(Strings.hide, #selector(NSApplication.hide(_:)), "h"),
                item(Strings.quit, #selector(NSApplication.terminate(_:)), "q"),
            ], named: Strings.appName, to: main)
        add(
            [
                item(Strings.undo, Selector(("undo:")), "z"),
                item(Strings.redo, Selector(("redo:")), "z", [.command, .shift]),
                item(Strings.cut, #selector(NSText.cut(_:)), "x"),
                item(Strings.copy, #selector(NSText.copy(_:)), "c"),
                item(Strings.paste, #selector(NSText.paste(_:)), "v"),
                item(Strings.selectAll, #selector(NSText.selectAll(_:)), "a"),
            ], named: Strings.editMenu, to: main)
        add(
            [
                item(Strings.closeWindow, #selector(NSWindow.performClose(_:)), "w"),
                item(Strings.minimize, #selector(NSWindow.performMiniaturize(_:)), "m"),
            ], named: Strings.windowMenu, to: main)
        return main
    }

    private static func add(_ items: [NSMenuItem], named title: String, to main: NSMenu) {
        let menu = NSMenu(title: title)
        menu.items = items
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        holder.submenu = menu
        main.addItem(holder)
    }

    private static func item(
        _ title: String, _ action: Selector, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }
}
