import AppKit
import Carbon.HIToolbox

/// A key and the modifiers held with it.
///
/// A modifier recorded on the right side of the keyboard only matches there,
/// so right ⌘M can be used while left ⌘M still minimizes windows. One recorded
/// on the left matches either side.
struct KeyShortcut: Equatable {
    struct Modifiers: OptionSet {
        let rawValue: Int
        static let control = Modifiers(rawValue: 1)
        static let option = Modifiers(rawValue: 2)
        static let shift = Modifiers(rawValue: 4)
        static let command = Modifiers(rawValue: 8)

        /// In the order macOS writes them, with how each shows up in an
        /// event: its general flag, its right-hand flag (NX_DEVICER…KEYMASK),
        /// and its Carbon value.
        fileprivate static let all: [(modifier: Modifiers, symbol: String, flag: NSEvent.ModifierFlags, right: UInt, carbon: Int)] = [
            (.control, "⌃", .control, 0x2000, controlKey),
            (.option, "⌥", .option, 0x40, optionKey),
            (.shift, "⇧", .shift, 0x04, shiftKey),
            (.command, "⌘", .command, 0x10, cmdKey),
        ]

        init(rawValue: Int) { self.rawValue = rawValue }

        init(_ flags: NSEvent.ModifierFlags) {
            self = Modifiers(Self.all.filter { flags.contains($0.flag) }.map(\.modifier))
        }

        /// Those held on the right side of the keyboard.
        init(rightSideOf flags: NSEvent.ModifierFlags) {
            self = Modifiers(Self.all.filter { flags.contains($0.flag) && flags.rawValue & $0.right != 0 }.map(\.modifier))
        }
    }

    var keyCode: UInt32
    var modifiers: Modifiers
    var rightSide: Modifiers = []

    /// Right ⌘M, wherever M is in the current keyboard layout.
    static var micDefault: KeyShortcut {
        KeyShortcut(
            keyCode: KeyboardLayout.keyCode(for: "m") ?? UInt32(kVK_ANSI_M),
            modifiers: .command,
            rightSide: .command
        )
    }

    var carbonModifiers: UInt32 {
        Modifiers.all.reduce(0) { modifiers.contains($1.modifier) ? $0 | UInt32($1.carbon) : $0 }
    }

    /// False for keys other apps can't do without: ones that type, and plain
    /// ⌘ with a key, which is a menu command somewhere.
    var isAllowed: Bool {
        if KeyboardLayout.functionKeys[Int(keyCode)] != nil { return true }
        if modifiers.isDisjoint(with: [.control, .option, .command]) { return false }
        return modifiers != .command || rightSide == .command
    }

    var label: String {
        let held = Modifiers.all.filter { modifiers.contains($0.modifier) }.map {
            rightSide.contains($0.modifier) ? localized("Right %@", $0.symbol) : $0.symbol
        }
        return (held + [KeyboardLayout.name(of: keyCode)]).joined(separator: rightSide.isEmpty ? "" : " ")
    }
}

extension KeyShortcut {
    init(event: NSEvent) {
        self.init(
            keyCode: UInt32(event.keyCode),
            modifiers: Modifiers(event.modifierFlags),
            rightSide: Modifiers(rightSideOf: event.modifierFlags)
        )
    }
}

/// How it is kept in the preferences.
extension KeyShortcut: RawRepresentable {
    init?(rawValue: String) {
        let parts = rawValue.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 3, (0..<128).contains(parts[0]) else { return nil }
        self.init(
            keyCode: UInt32(parts[0]),
            modifiers: Modifiers(rawValue: parts[1]),
            rightSide: Modifiers(rawValue: parts[2]).intersection(Modifiers(rawValue: parts[1]))
        )
        guard isAllowed else { return nil }
    }

    var rawValue: String { "\(keyCode):\(modifiers.rawValue):\(rightSide.rawValue)" }
}

/// Keys and what they type in the current layout, or in its Latin stand-in
/// when the layout has no Latin letters, such as Russian.
enum KeyboardLayout {
    static func keyCode(for character: Character) -> UInt32? {
        (0..<UInt32(128)).first { self.character(of: $0) == String(character) }
    }

    static func name(of keyCode: UInt32) -> String {
        functionKeys[Int(keyCode)] ?? specialKeys[Int(keyCode)] ?? character(of: keyCode)?.uppercased() ?? "?"
    }

    private static func character(of keyCode: UInt32) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return data.withUnsafeBytes { bytes in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            var deadKeys: UInt32 = 0
            var length = 0
            var typed = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(
                layout, UInt16(keyCode), UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, typed.count, &length, &typed
            )
            let text = String(utf16CodeUnits: typed, count: length)
            return status == noErr && text.contains { !$0.isWhitespace && $0.asciiValue ?? 32 >= 32 } ? text : nil
        }
    }

    static let functionKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]

    private static let specialKeys: [Int: String] = [
        kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Space: "␣", kVK_Delete: "⌫",
        kVK_ForwardDelete: "⌦", kVK_Escape: "⎋", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
    ]
}
