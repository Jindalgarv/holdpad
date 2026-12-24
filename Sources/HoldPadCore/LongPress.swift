/// Tells a long press of an ordinary key from normal typing.
///
/// The first key press is kept back. A quick release, or another key, means it was typing, so it is
/// let through late. If neither happens before the timer ends, the press opens the pad instead.
public struct LongPress: Equatable, Sendable {
    /// How long the key must be down, in seconds.
    public static let delay = 0.3

    public enum Answer: Equatable, Sendable {
        /// Let the event through.
        case pass
        /// Stop the event.
        case swallow
        /// Stop the event, remember it and start the timer.
        case keepBack
        /// Type the remembered press first, then let this event through.
        case typeThenPass
        /// Stop the event and close the pad.
        case release
        /// Close the pad, whose release was missed, then treat this as a new press.
        case releaseThenKeepBack
    }

    private enum State: Sendable {
        case idle, waiting, held, typing
    }

    private var state = State.idle

    public init() {}

    public var isHeld: Bool { state == .held }

    public mutating func keyDown(isRepeat: Bool, hasModifiers: Bool) -> Answer {
        switch state {
        case .typing where isRepeat:
            return .pass
        case .waiting where isRepeat, .held where isRepeat:
            return .swallow
        case .idle where isRepeat:
            return .pass
        case .held:
            state = .waiting
            return .releaseThenKeepBack
        default:
            // A shortcut such as command+space is never a long press.
            state = hasModifiers ? .typing : .waiting
            return hasModifiers ? .pass : .keepBack
        }
    }

    public mutating func keyUp() -> Answer {
        defer { state = .idle }
        switch state {
        case .waiting: return .typeThenPass
        case .held: return .release
        case .idle, .typing: return .pass
        }
    }

    /// Another key went down. Fast typists press the next key before letting go of the last.
    public mutating func otherKeyDown() -> Answer {
        guard state == .waiting else { return .pass }
        state = .typing
        return .typeThenPass
    }

    /// Returns true if the pad should open.
    public mutating func timerEnded() -> Bool {
        guard state == .waiting else { return false }
        state = .held
        return true
    }
}
