import Foundation

/// Finds which taught shape a drawing looks like.
public enum ShapeMatcher {
    /// How alike two drawings must be, from -1 to 1.
    static let acceptedScore = 0.88
    /// How far ahead of the runner-up the best shape must be.
    static let clearLead = 0.01
    /// How much direction of travel counts, compared with position.
    static let directionWeight = 0.6
    static let largestTilt = 20 * Double.pi / 180
    /// The most a loop and an open stroke can score against each other. Always too low to match.
    static let mixedLimit = 0.8

    /// The one shape that clearly matches, or nil.
    public static func match(_ sample: ShapeSample, among shapes: [PadShape]) -> PadShape? {
        let ranked = shapes
            .map { (shape: $0, score: score(sample, against: $0.samples)) }
            .sorted { $0.score > $1.score }
        guard let best = ranked.first, best.score >= acceptedScore else { return nil }
        if ranked.count > 1, best.score - ranked[1].score < clearLead { return nil }
        return best.shape
    }

    /// The best score against any of a shape's drawings.
    public static func score(_ sample: ShapeSample, against samples: [ShapeSample]) -> Double {
        samples.map { score(sample, $0) }.max() ?? -1
    }

    static func score(_ a: ShapeSample, _ b: ShapeSample) -> Double {
        guard a.isLoop == b.isLoop else {
            return min(compare(a.line, b.line, shift: 0), mixedLimit)
        }
        guard let loop = a.loops.first else {
            return compare(a.line, b.line, shift: 0)
        }
        var best = -1.0
        for other in b.loops {
            for shift in 0..<other.points.count {
                best = max(best, compare(loop, other, shift: shift))
            }
        }
        return best
    }

    /// Compares two outlines after turning one by up to `largestTilt` to line them up.
    private static func compare(_ a: ShapeSample.Outline, _ b: ShapeSample.Outline, shift: Int) -> Double {
        let count = min(a.points.count, b.points.count)
        var along = 0.0
        var across = 0.0
        for index in 0..<count {
            let other = (index + shift) % count
            let p = a.points[index], q = b.points[other]
            along += (1 - directionWeight) * (p.x * q.x + p.y * q.y)
            across += (1 - directionWeight) * (p.x * q.y - p.y * q.x)
            let d = a.directions[index], e = b.directions[other]
            along += directionWeight * (d.x * e.x + d.y * e.y)
            across += directionWeight * (d.x * e.y - d.y * e.x)
        }
        let tilt = min(max(atan2(across, along), -largestTilt), largestTilt)
        return along * cos(tilt) + across * sin(tilt)
    }
}

/// Collects the drawings for a new shape and checks that they agree.
public struct ShapeTeacher: Sendable {
    public static let drawingsNeeded = 3
    /// New drawings must be at least this close to the first one.
    static let sameShape = 0.85
    /// Closer than this to another shape, and the two would be mixed up.
    static let tooClose = 0.97

    public enum Answer: Equatable, Sendable {
        case accepted
        case finished
        /// It doesn't look like the first drawing.
        case different
        /// It looks too much like this existing shape.
        case clashes(with: String)
        case unreadable
    }

    public private(set) var samples: [ShapeSample] = []
    private let otherShapes: [PadShape]

    public init(otherShapes: [PadShape]) {
        self.otherShapes = otherShapes
    }

    public var isFinished: Bool { samples.count >= ShapeTeacher.drawingsNeeded }

    public mutating func add(_ stroke: [PadPoint]) -> Answer {
        guard !isFinished else { return .finished }
        guard let sample = ShapeSample(stroke: stroke) else { return .unreadable }
        let clash = otherShapes.first { ShapeMatcher.score(sample, against: $0.samples) >= ShapeTeacher.tooClose }
        if let clash { return .clashes(with: clash.name) }
        if let first = samples.first, ShapeMatcher.score(sample, first) < ShapeTeacher.sameShape { return .different }
        samples.append(sample)
        return isFinished ? .finished : .accepted
    }
}
