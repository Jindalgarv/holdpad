import Foundation

/// What an edge slider changes.
public enum SliderControl: String, Codable, CaseIterable, Sendable {
    case brightness, volume, off
}

public enum MediaCommand: String, CaseIterable, Sendable {
    case playPause, next, previous, mute
}

/// Something a button or shape does.
public struct PadAction: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// playPause, next, previous or mute
        case media
        /// A keyboard shortcut, such as "cmd+shift+4"
        case keys
        /// A web address, a file or folder path, or an app's name
        case open
        /// The name of a shortcut in Apple's Shortcuts app
        case shortcut
    }

    public var type: Kind
    public var value: String

    public init(_ type: Kind, _ value: String) {
        self.type = type
        self.value = value
    }

    /// The action in plain words, such as "Press ⇧⌘4".
    public var summary: String {
        switch type {
        case .media:
            switch MediaCommand(rawValue: value) {
            case .playPause: return "Play or pause"
            case .next: return "Next track"
            case .previous: return "Previous track"
            case .mute: return "Mute"
            case nil: return value
            }
        case .keys:
            guard let combo = KeyCombo(value), let key = value.split(separator: "+").last else { return value }
            let symbols: [(KeyCombo.Modifier, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
            let modifiers = symbols.filter { combo.modifiers.contains($0.0) }.map { $0.1 }.joined()
            return "Press " + modifiers + key.trimmingCharacters(in: .whitespaces).capitalized
        case .open: return "Open \(value)"
        case .shortcut: return "Run “\(value)”"
        }
    }

    /// What's wrong with this action, or nil if it can run.
    public var problem: String? {
        switch type {
        case .media where MediaCommand(rawValue: value) == nil:
            return "“\(value)” isn't a media command. Use playPause, next, previous or mute."
        case .keys where KeyCombo(value) == nil:
            return "“\(value)” isn't a shortcut HoldPad can read. Write it like cmd+shift+4."
        case .open, .shortcut:
            return value.allSatisfy(\.isWhitespace) ? "The action needs something to open or run." : nil
        default:
            return nil
        }
    }
}

public struct PadButton: Codable, Equatable, Sendable {
    public var title: String
    /// The name of an SF Symbol, such as "playpause.fill". Without one, the title is shown.
    public var symbol: String?
    public var action: PadAction

    public init(title: String, symbol: String?, action: PadAction) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }
}

public struct PadShape: Codable, Equatable, Sendable {
    public var name: String
    public var action: PadAction
    public var samples: [ShapeSample]

    public init(name: String, action: PadAction, samples: [ShapeSample]) {
        self.name = name
        self.action = action
        self.samples = samples
    }
}

/// A problem in the settings file, worded for the person who edited it.
public struct SettingsProblem: Error, Equatable, Sendable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }
}

/// Everything in the settings file.
public struct PadSettings: Equatable, Sendable {
    public static let mostButtons = 8

    public var holdKey = HoldKey.modifier(.rightOption)
    public var showOverlay = true
    /// Show the current song or video on the pad.
    public var showNowPlaying = true
    public var leftEdge = SliderControl.brightness
    public var rightEdge = SliderControl.volume
    public var buttons: [PadButton] = [
        PadButton(title: "Previous", symbol: "backward.fill", action: PadAction(.media, "previous")),
        PadButton(title: "Play", symbol: "playpause.fill", action: PadAction(.media, "playPause")),
        PadButton(title: "Next", symbol: "forward.fill", action: PadAction(.media, "next")),
    ]
    public var shapes: [PadShape] = StarterShapes.all

    public init() {}

    public var layout: PadLayout {
        PadLayout(buttonCount: buttons.count, hasLeftSlider: leftEdge != .off, hasRightSlider: rightEdge != .off)
    }

    // MARK: Reading and writing the file

    /// Reads the file's contents. Throws a `SettingsProblem` that can be shown as it is.
    public static func read(_ data: Data) throws -> PadSettings {
        let settings: PadSettings
        do {
            settings = try JSONDecoder().decode(PadSettings.self, from: data)
        } catch let error as DecodingError {
            throw SettingsProblem(describe(error))
        }
        try settings.check()
        return settings
    }

    public func fileContents() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    private func check() throws {
        if buttons.count > PadSettings.mostButtons {
            throw SettingsProblem("There can be at most \(PadSettings.mostButtons) buttons.")
        }
        for button in buttons {
            if let problem = button.action.problem { throw SettingsProblem("Button “\(button.title)”: \(problem)") }
        }
        var names: Set<String> = []
        for shape in shapes {
            if let problem = shape.action.problem { throw SettingsProblem("Shape “\(shape.name)”: \(problem)") }
            if shape.samples.isEmpty { throw SettingsProblem("Shape “\(shape.name)” has no drawings.") }
            if !names.insert(shape.name.lowercased()).inserted {
                throw SettingsProblem("Two shapes are called “\(shape.name)”.")
            }
        }
    }

    private static func describe(_ error: DecodingError) -> String {
        func place(_ path: [CodingKey]) -> String {
            let names = path.map { key in key.intValue.map { "item \($0 + 1)" } ?? key.stringValue }
            return names.isEmpty ? "the file" : names.joined(separator: ", ")
        }
        switch error {
        case .keyNotFound(let key, let context):
            return "“\(key.stringValue)” is missing from \(place(context.codingPath))."
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            return "The value of \(place(context.codingPath)) is the wrong type."
        case .dataCorrupted(let context):
            return context.codingPath.isEmpty
                ? "It isn't valid JSON. Look for a missing comma, quote or bracket."
                : "The value of \(place(context.codingPath)) isn't one HoldPad knows."
        @unknown default:
            return "It can't be read."
        }
    }
}

/// Anything left out of the file keeps its default.
extension PadSettings: Codable {
    private enum CodingKeys: String, CodingKey {
        case holdKey, showOverlay, showNowPlaying, leftEdge, rightEdge, buttons, shapes
    }

    public init(from decoder: Decoder) throws {
        self.init()
        let file = try decoder.container(keyedBy: CodingKeys.self)
        holdKey = try file.decodeIfPresent(HoldKey.self, forKey: .holdKey) ?? holdKey
        showOverlay = try file.decodeIfPresent(Bool.self, forKey: .showOverlay) ?? showOverlay
        showNowPlaying = try file.decodeIfPresent(Bool.self, forKey: .showNowPlaying) ?? showNowPlaying
        leftEdge = try file.decodeIfPresent(SliderControl.self, forKey: .leftEdge) ?? leftEdge
        rightEdge = try file.decodeIfPresent(SliderControl.self, forKey: .rightEdge) ?? rightEdge
        buttons = try file.decodeIfPresent([PadButton].self, forKey: .buttons) ?? buttons
        shapes = try file.decodeIfPresent([PadShape].self, forKey: .shapes) ?? shapes
    }
}
