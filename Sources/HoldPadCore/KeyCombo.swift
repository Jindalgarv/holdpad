/// A keyboard shortcut written as text, such as "cmd+shift+4".
public struct KeyCombo: Equatable, Sendable {
    public enum Modifier: String, CaseIterable, Sendable {
        case control, option, shift, command
    }

    public let modifiers: Set<Modifier>
    /// The key's position on a US keyboard, which is how macOS numbers keys.
    public let keyCode: UInt16

    /// Fails unless the text is any number of modifiers followed by one known key.
    public init?(_ text: String) {
        let parts = text.lowercased()
            .split(separator: "+", omittingEmptySubsequences: false)
            .map { part in String(part).filter { !$0.isWhitespace } }
        guard let key = parts.last, let code = KeyCombo.keyCodes[key] else { return nil }

        var found: Set<Modifier> = []
        for part in parts.dropLast() {
            guard let modifier = KeyCombo.modifierNames[part] else { return nil }
            found.insert(modifier)
        }
        modifiers = found
        keyCode = code
    }

    static func keyCode(named name: String) -> UInt16? { keyCodes[name] }

    /// The usual name of a key, such as "space", or nil if it has none here.
    static func name(ofKeyCode code: UInt16) -> String? {
        if code == 36 { return "return" }
        if code == 53 { return "escape" }
        return keyCodes.filter { $0.value == code }.map { $0.key }.min { $0.count < $1.count }
    }

    private static let modifierNames: [String: Modifier] = [
        "cmd": .command, "command": .command, "⌘": .command,
        "ctrl": .control, "control": .control, "⌃": .control,
        "opt": .option, "option": .option, "alt": .option, "⌥": .option,
        "shift": .shift, "⇧": .shift,
    ]

    private static let keyCodes: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11,
        "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35,
        "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
        "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29,
        "=": 24, "equal": 24, "-": 27, "minus": 27, "[": 33, "]": 30, "'": 39, ";": 41, "\\": 42,
        ",": 43, "/": 44, ".": 47, "`": 50,
        "return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51, "escape": 53, "esc": 53,
        "forwarddelete": 117, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
        "left": 123, "right": 124, "down": 125, "up": 126,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97,
        "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111,
    ]
}
