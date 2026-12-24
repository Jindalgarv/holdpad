import AppKit
import HoldPadCore

/// Why an action couldn't run, worded for the on-screen pad.
struct ActionProblem: Error {
    let message: String
}

/// Carries out what a button or shape is set to do.
@MainActor
enum ActionRunner {
    static func run(_ action: PadAction) throws {
        switch action.type {
        case .media:
            guard let command = MediaCommand(rawValue: action.value) else { throw ActionProblem(message: "Unknown media command") }
            MediaKey.press(command)
        case .keys:
            guard let combo = KeyCombo(action.value) else { throw ActionProblem(message: "Unknown shortcut") }
            KeyPress.send(combo)
        case .open:
            try open(action.value.trimmingCharacters(in: .whitespacesAndNewlines))
        case .shortcut:
            try launch("/usr/bin/shortcuts", ["run", action.value])
        }
    }

    /// Opens a web address, a path, or an app by name.
    private static func open(_ value: String) throws {
        if value.hasPrefix("/") || value.hasPrefix("~") {
            let path = (value as NSString).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: path) else { throw ActionProblem(message: "File not found") }
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        } else if value.contains(":"), let url = URL(string: value), url.scheme != nil {
            NSWorkspace.shared.open(url)
        } else {
            try launch("/usr/bin/open", ["-a", value])
        }
    }

    private static func launch(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw ActionProblem(message: "Couldn’t start it")
        }
    }
}

/// Presses keyboard shortcuts.
enum KeyPress {
    /// Marks HoldPad's own key events, so it doesn't mistake them for the held key.
    static let marker: Int64 = 0x484F_4C44

    static func send(_ combo: KeyCombo) {
        let source = CGEventSource(stateID: .privateState)
        let modifiers = modifierKeys.filter { combo.modifiers.contains($0.modifier) }
        var flags = CGEventFlags()

        func post(_ key: CGKeyCode, isDown: Bool) {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: isDown) else { return }
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: marker)
            event.post(tap: .cghidEventTap)
        }

        // Press the modifiers too: some system shortcuts ignore a key that only carries their flags.
        for modifier in modifiers {
            flags.insert(modifier.flag)
            post(modifier.key, isDown: true)
        }
        post(CGKeyCode(combo.keyCode), isDown: true)
        post(CGKeyCode(combo.keyCode), isDown: false)
        for modifier in modifiers.reversed() {
            flags.remove(modifier.flag)
            post(modifier.key, isDown: false)
        }
    }

    private static let modifierKeys: [(modifier: KeyCombo.Modifier, key: CGKeyCode, flag: CGEventFlags)] = [
        (.control, 59, .maskControl),
        (.option, 58, .maskAlternate),
        (.shift, 56, .maskShift),
        (.command, 55, .maskCommand),
    ]
}

/// Presses the media keys.
@MainActor
enum MediaKey {
    static func press(_ command: MediaCommand) {
        let key: Int
        switch command {
        case .mute: key = 7
        case .playPause: key = 16
        case .next: key = 17
        case .previous: key = 18
        }
        for state in [0xA, 0xB] { // down, then up
            let event = NSEvent.otherEvent(
                with: .systemDefined, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                timestamp: 0, windowNumber: 0, context: nil,
                subtype: 8, data1: (key << 16) | (state << 8), data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
