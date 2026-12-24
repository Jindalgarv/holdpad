/// Something the pad wants the app to do.
public enum PadEvent: Equatable, Sendable {
    case sliderBegan(PadEdge)
    /// A change from -1 to 1, where 1 is the whole range.
    case sliderMoved(PadEdge, by: Double)
    case sliderEnded(PadEdge)
    /// The button under the finger, or nil when the finger has slid off it.
    case buttonHighlighted(Int?)
    case buttonPressed(Int)
    case strokeChanged([PadPoint])
    case strokeEnded([PadPoint])
    /// The gesture stopped without a result.
    case cancelled
}

/// Turns the held key and raw touches into pad events.
///
/// It is a plain value with no clock and no system calls, so tests can play touches into it.
public struct PadSession: Sendable {
    /// Moving this far (in fractions of the pad's height) changes a slider by its whole range.
    static let sliderTravel = 0.7
    /// A slider ignores movement smaller than this, so a resting finger doesn't drift it.
    static let sliderDeadZone = 0.015
    /// A finger in the middle must move this far before it counts as drawing.
    static let drawThreshold = 0.03
    /// Strokes shorter than this are ignored.
    static let minimumStroke = 0.25
    /// A button must be released within this many seconds.
    static let longestTap = 1.0

    private struct Track: Sendable {
        var id: Int
        var device: Int
        var zone: PadZone
        var start: PadPoint
        var last: PadPoint
        var startTime: Double
        /// The finger was already down when the key was pressed.
        var wasResting: Bool
        var hasMoved = false
        var isInsideButton = true
        var points: [PadPoint] = []
    }

    private enum Phase: Sendable {
        case idle
        case tracking(Track)
        /// Several fingers landed. Leave them to macOS until they have all lifted.
        case ignoring(device: Int)
    }

    public private(set) var isHeld = false
    private var phase = Phase.idle
    private var layout = PadLayout(buttonCount: 0)
    private var fingersDown: [Int: [PadTouch]] = [:]
    private var restingFingers: Set<Int> = []

    public init() {}

    /// True while the pointer should stay where it is.
    public var holdsPointer: Bool {
        if case .tracking = phase { return isHeld }
        return false
    }

    /// True while a press belongs to the pad. A still finger in the middle keeps its normal click.
    public var blocksClicks: Bool {
        guard isHeld, case .tracking(let track) = phase else { return false }
        return track.zone != .canvas || track.hasMoved
    }

    public mutating func keyDown(layout: PadLayout) {
        self.layout = layout
        isHeld = true
        phase = .idle
        restingFingers = Set(fingersDown.values.joined().map(\.id))
    }

    /// Releasing the key ends a stroke or slider, but never presses a button.
    public mutating func keyUp() -> [PadEvent] {
        guard isHeld else { return [] }
        isHeld = false
        guard case .tracking(let track) = phase else {
            phase = .idle
            return []
        }
        phase = .idle
        if case .button = track.zone { return [.cancelled] }
        return finish(track, at: track.startTime)
    }

    /// Feeds in every finger currently on one trackpad. An empty list means they all lifted.
    public mutating func update(_ touches: [PadTouch], device: Int, at time: Double) -> [PadEvent] {
        fingersDown[device] = touches.isEmpty ? nil : touches
        guard isHeld else { return [] }

        switch phase {
        case .ignoring(let ignoredDevice):
            if ignoredDevice == device, touches.isEmpty { phase = .idle }
            return []

        case .idle:
            guard let finger = touches.first else { return [] }
            guard touches.count == 1 else {
                phase = .ignoring(device: device)
                return []
            }
            return begin(finger, device: device, at: time)

        case .tracking(let track):
            guard track.device == device else { return [] }
            if touches.count > 1 {
                phase = .ignoring(device: device)
                return [.cancelled]
            }
            guard let finger = touches.first, finger.id == track.id else {
                phase = .idle
                return finish(track, at: time)
            }
            return move(track, to: finger.point)
        }
    }

    // MARK: Steps

    private mutating func begin(_ finger: PadTouch, device: Int, at time: Double) -> [PadEvent] {
        let zone = layout.zone(at: finger.point)
        phase = .tracking(Track(
            id: finger.id, device: device, zone: zone, start: finger.point, last: finger.point,
            startTime: time, wasResting: restingFingers.contains(finger.id)))
        // Finger numbers get reused, so only the first touch after the key press can be a resting one.
        restingFingers = []

        switch zone {
        case .slider(let edge): return [.sliderBegan(edge)]
        case .button(let index): return [.buttonHighlighted(index)]
        case .canvas: return []
        }
    }

    private mutating func move(_ old: Track, to point: PadPoint) -> [PadEvent] {
        var track = old
        var events: [PadEvent] = []

        switch track.zone {
        case .slider(let edge):
            if track.hasMoved {
                let change = (point.y - track.last.y) / PadSession.sliderTravel
                if change != 0 { events = [.sliderMoved(edge, by: change)] }
            } else if abs(point.y - track.start.y) > PadSession.sliderDeadZone {
                track.hasMoved = true
            }

        case .button(let index):
            let isInside = layout.zone(at: point) == .button(index)
            if isInside != track.isInsideButton {
                track.isInsideButton = isInside
                events = [.buttonHighlighted(isInside ? index : nil)]
            }

        case .canvas:
            if track.hasMoved {
                track.points.append(point)
                events = [.strokeChanged(track.points)]
            } else if point.distance(to: track.start) > PadSession.drawThreshold {
                track.hasMoved = true
                track.points = [track.start, point]
                events = [.strokeChanged(track.points)]
            }
        }

        track.last = point
        phase = .tracking(track)
        return events
    }

    private func finish(_ track: Track, at time: Double) -> [PadEvent] {
        switch track.zone {
        case .slider(let edge):
            return [.sliderEnded(edge)]

        case .button(let index):
            let isTap = time - track.startTime <= PadSession.longestTap
            return isTap && track.isInsideButton && !track.wasResting ? [.buttonPressed(index)] : [.cancelled]

        case .canvas:
            guard track.hasMoved else { return [] }
            let length = zip(track.points, track.points.dropFirst()).reduce(0.0) { $0 + $1.0.distance(to: $1.1) }
            return length >= PadSession.minimumStroke ? [.strokeEnded(track.points)] : [.cancelled]
        }
    }
}
