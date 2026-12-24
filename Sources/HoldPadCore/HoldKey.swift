/// The key that turns the trackpad into a pad.
public enum HoldKey: Equatable, Sendable {
    /// Opens the pad at once.
    case modifier(ModifierKey)
    /// Any other key, by key code. It opens the pad after a long press, and a quick tap still types it.
    case typing(UInt16)

    /// Reads a name such as "rightOption", "space" or "key10".
    public init?(name: String) {
        if let modifier = ModifierKey(rawValue: name) {
            self = .modifier(modifier)
        } else if let code = KeyCombo.keyCode(named: name.lowercased()) {
            self = .typing(code)
        } else if name.hasPrefix("key"), let code = UInt16(name.dropFirst(3)), HoldKey.canHold(code) {
            self = .typing(code)
        } else {
            return nil
        }
    }

    /// Makes the hold key for a key someone pressed. Fails for Caps Lock, which macOS treats as a switch.
    public init?(keyCode: UInt16) {
        if let modifier = ModifierKey.allCases.first(where: { $0.keyCode == keyCode }) {
            self = .modifier(modifier)
        } else if HoldKey.canHold(keyCode) {
            self = .typing(keyCode)
        } else {
            return nil
        }
    }

    private static func canHold(_ code: UInt16) -> Bool {
        code < 128 && code != 57 && !ModifierKey.allCases.contains { $0.keyCode == code }
    }

    /// How the key is written in the settings file.
    public var name: String {
        switch self {
        case .modifier(let modifier): return modifier.rawValue
        case .typing(let code): return KeyCombo.name(ofKeyCode: code) ?? "key\(code)"
        }
    }

    public var label: String {
        switch self {
        case .modifier(let modifier): return modifier.label
        case .typing(let code):
            guard let name = KeyCombo.name(ofKeyCode: code) else { return "key \(code)" }
            return name.count == 1 ? name.uppercased() : name.prefix(1).uppercased() + name.dropFirst()
        }
    }
}

extension HoldKey: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let key = HoldKey(name: try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown key.")
        }
        self = key
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(name)
    }
}

/// A key that macOS reports as a modifier, so holding it types nothing.
public enum ModifierKey: String, CaseIterable, Sendable {
    case rightOption, leftOption, rightCommand, leftCommand
    case rightControl, leftControl, rightShift, leftShift, fn

    /// The bit macOS sets for this exact key, telling left from right.
    public var exactFlag: UInt64 {
        switch self {
        case .leftControl: return 0x0001
        case .leftShift: return 0x0002
        case .rightShift: return 0x0004
        case .leftCommand: return 0x0008
        case .rightCommand: return 0x0010
        case .leftOption: return 0x0020
        case .rightOption: return 0x0040
        case .rightControl: return 0x2000
        case .fn: return 0x80_0000
        }
    }

    /// The bit macOS sets for either key of the pair.
    public var generalFlag: UInt64 {
        switch self {
        case .leftShift, .rightShift: return 0x2_0000
        case .leftControl, .rightControl: return 0x4_0000
        case .leftOption, .rightOption: return 0x8_0000
        case .leftCommand, .rightCommand: return 0x10_0000
        case .fn: return 0x80_0000
        }
    }

    public var keyCode: UInt16 {
        switch self {
        case .rightCommand: return 54
        case .leftCommand: return 55
        case .leftShift: return 56
        case .leftOption: return 58
        case .leftControl: return 59
        case .rightShift: return 60
        case .rightOption: return 61
        case .rightControl: return 62
        case .fn: return 63
        }
    }

    public var label: String {
        switch self {
        case .rightOption: return "right ⌥"
        case .leftOption: return "left ⌥"
        case .rightCommand: return "right ⌘"
        case .leftCommand: return "left ⌘"
        case .rightControl: return "right ⌃"
        case .leftControl: return "left ⌃"
        case .rightShift: return "right ⇧"
        case .leftShift: return "left ⇧"
        case .fn: return "fn"
        }
    }

    /// True when this key is down and no other modifier is, given an event's modifier bits.
    public func isHeldAlone(in flags: UInt64) -> Bool {
        let allModifiers: UInt64 = 0x1E_0000 // shift, control, option and command
        return flags & exactFlag != 0 && flags & allModifiers & ~generalFlag == 0
    }
}
