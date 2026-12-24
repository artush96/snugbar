import Carbon.HIToolbox
import SnugbarCore

/// Translates between key positions and what is printed on the user's keyboard.
@MainActor
enum KeyNames {
    private static let special: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ANSI_KeypadEnter: "⌅",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    static func describe(_ shortcut: Shortcut) -> String {
        var text = ""
        if shortcut.modifiers.contains(.control) { text += "⌃" }
        if shortcut.modifiers.contains(.option) { text += "⌥" }
        if shortcut.modifiers.contains(.shift) { text += "⇧" }
        if shortcut.modifiers.contains(.command) { text += "⌘" }
        return text + name(of: shortcut.keyCode)
    }

    /// A key without a character of its own.
    static func isSpecial(_ keyCode: UInt16) -> Bool { special[Int(keyCode)] != nil }

    static func isFunctionKey(_ keyCode: UInt16) -> Bool {
        special[Int(keyCode)].map { $0.count > 1 && $0.hasPrefix("F") } ?? false
    }

    static func name(of keyCode: UInt16) -> String {
        if let name = special[Int(keyCode)] { return name }
        return character(for: keyCode)?.uppercased() ?? "#\(keyCode)"
    }

    /// The key that types `character`, so "Q" stays Q on every keyboard layout.
    static func keyCode(for character: String) -> UInt16? {
        (0..<UInt16(128)).first { special[Int($0)] == nil && Self.character(for: $0) == character }
    }

    private static func character(for keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
            let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        var deadKeys: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) { layout in
            UCKeyTranslate(
                layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, characters.count, &length, &characters)
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: characters, count: length)
        return text.unicodeScalars.allSatisfy { $0.value > 32 && $0.value != 127 } ? text : nil
    }
}

/// Common shortcuts, including ones macOS catches before the recorder could see them.
enum ShortcutPreset: CaseIterable {
    case copy, paste, cut, undo, redo, selectAll, find, save, newTab, closeTab, screenshotArea,
        screenshotScreen
    case lockScreen, spotlight

    @MainActor var shortcut: Shortcut {
        switch self {
        case .copy: letter("c")
        case .paste: letter("v")
        case .cut: letter("x")
        case .undo: letter("z")
        case .redo: letter("z", [.command, .shift])
        case .selectAll: letter("a")
        case .find: letter("f")
        case .save: letter("s")
        case .newTab: letter("t")
        case .closeTab: letter("w")
        case .lockScreen: letter("q", [.command, .control])
        // macOS ties these to the key position, whatever the layout prints there.
        case .screenshotArea: Shortcut(keyCode: UInt16(kVK_ANSI_4), modifiers: [.command, .shift])
        case .screenshotScreen: Shortcut(keyCode: UInt16(kVK_ANSI_3), modifiers: [.command, .shift])
        case .spotlight: Shortcut(keyCode: UInt16(kVK_Space), modifiers: .command)
        }
    }

    var symbol: String {
        switch self {
        case .copy: "doc.on.doc"
        case .paste: "doc.on.clipboard"
        case .cut: "scissors"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .selectAll: "checklist"
        case .find: "magnifyingglass"
        case .save: "square.and.arrow.down"
        case .newTab: "plus.square"
        case .closeTab: "xmark.square"
        case .screenshotArea: "camera.viewfinder"
        case .screenshotScreen: "camera"
        case .lockScreen: "lock"
        case .spotlight: "sparkle.magnifyingglass"
        }
    }

    var title: String {
        switch self {
        case .copy: Strings.copy
        case .paste: Strings.paste
        case .cut: Strings.cut
        case .undo: Strings.undo
        case .redo: Strings.redo
        case .selectAll: Strings.selectAll
        case .find: Strings.find
        case .save: Strings.save
        case .newTab: Strings.newTab
        case .closeTab: Strings.closeTab
        case .screenshotArea: Strings.screenshot
        case .screenshotScreen: Strings.screenshotScreen
        case .lockScreen: Strings.lockScreen
        case .spotlight: Strings.spotlight
        }
    }

    @MainActor private func letter(_ letter: String, _ modifiers: Shortcut.Modifiers = .command) -> Shortcut {
        let usual: [String: Int] = [
            "a": kVK_ANSI_A, "c": kVK_ANSI_C, "f": kVK_ANSI_F, "q": kVK_ANSI_Q, "s": kVK_ANSI_S,
            "t": kVK_ANSI_T, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "z": kVK_ANSI_Z,
        ]
        let keyCode = KeyNames.keyCode(for: letter) ?? UInt16(usual[letter] ?? kVK_ANSI_A)
        return Shortcut(keyCode: keyCode, modifiers: modifiers)
    }
}
