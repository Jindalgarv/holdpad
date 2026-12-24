import Foundation

/// One drawing of a shape, reduced to evenly spaced points so drawings can be compared.
public struct ShapeSample: Equatable, Sendable {
    static let pointCount = 48
    /// A stroke counts as a loop when its ends are this close, compared with its size.
    static let loopGap = 0.45

    /// Position and direction of travel at each point, centred and scaled to a standard size.
    struct Outline: Equatable, Sendable {
        var points: [PadPoint]
        var directions: [PadPoint]
    }

    /// The drawing in trackpad coordinates, for showing and saving.
    public let points: [PadPoint]
    let line: Outline
    /// Set only when the drawing is a loop: the same loop drawn each way round.
    let loops: [Outline]

    /// Fails when there is nothing to compare, such as a stroke that never moved.
    public init?(stroke: [PadPoint]) {
        let real = stroke.filter { $0.x.isFinite && $0.y.isFinite }
        guard let first = real.first,
              let even = ShapeSample.resample(real, count: ShapeSample.pointCount) else { return nil }
        points = even

        // Work in square units from here on, so the comparison sees the shape the finger drew.
        let square = even.map { PadPoint(x: $0.x * PadPoint.aspect, y: $0.y) }
        line = ShapeSample.outline(square, isLoop: false)

        let width = ShapeSample.spread(square.map(\.x))
        let height = ShapeSample.spread(square.map(\.y))
        let size = max(width, height)
        let gap = even[0].distance(to: even[even.count - 1])
        if gap < ShapeSample.loopGap * size, ShapeSample.length(even) > 2 * size,
           let closed = ShapeSample.resample(real + [first], count: ShapeSample.pointCount + 1) {
            let loop = closed.dropLast().map { PadPoint(x: $0.x * PadPoint.aspect, y: $0.y) }
            loops = [
                ShapeSample.outline(loop, isLoop: true),
                ShapeSample.outline(loop.reversed(), isLoop: true),
            ]
        } else {
            loops = []
        }
    }

    public var isLoop: Bool { !loops.isEmpty }

    // MARK: Geometry

    private static func spread(_ values: [Double]) -> Double {
        (values.max() ?? 0) - (values.min() ?? 0)
    }

    private static func length(_ path: [PadPoint]) -> Double {
        zip(path, path.dropFirst()).reduce(0.0) { $0 + $1.0.distance(to: $1.1) }
    }

    /// Places `count` points at equal distances along the path.
    private static func resample(_ path: [PadPoint], count: Int) -> [PadPoint]? {
        let total = length(path)
        guard path.count > 1, total > 0.0001 else { return nil }

        var result = [path[0]]
        var segment = 1
        var travelled = 0.0
        for step in 1..<(count - 1) {
            let target = total * Double(step) / Double(count - 1)
            while segment < path.count - 1,
                  travelled + path[segment - 1].distance(to: path[segment]) < target {
                travelled += path[segment - 1].distance(to: path[segment])
                segment += 1
            }
            let from = path[segment - 1], to = path[segment]
            let size = from.distance(to: to)
            let part = size > 0 ? min(1, (target - travelled) / size) : 0
            result.append(PadPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part))
        }
        result.append(path[path.count - 1])
        return result
    }

    private static func outline(_ path: [PadPoint], isLoop: Bool) -> Outline {
        let count = path.count
        let total = Double(count)
        let centreX = path.reduce(0.0) { $0 + $1.x } / total
        let centreY = path.reduce(0.0) { $0 + $1.y } / total
        let centred = path.map { PadPoint(x: $0.x - centreX, y: $0.y - centreY) }
        let size = centred.reduce(0.0) { $0 + $1.x * $1.x + $1.y * $1.y }.squareRoot()
        let scale = size > 0 ? 1 / size : 0

        let directions = (0..<count).map { index -> PadPoint in
            let before = isLoop ? (index + count - 2) % count : max(index - 2, 0)
            let after = isLoop ? (index + 2) % count : min(index + 2, count - 1)
            let dx = path[after].x - path[before].x
            let dy = path[after].y - path[before].y
            let size = (dx * dx + dy * dy).squareRoot()
            let scale = size > 0 ? 1 / (size * total.squareRoot()) : 0
            return PadPoint(x: dx * scale, y: dy * scale)
        }
        return Outline(points: centred.map { PadPoint(x: $0.x * scale, y: $0.y * scale) }, directions: directions)
    }
}

/// Saved as one short line of text, such as "120,800 131,799 …", in thousandths of the pad.
extension ShapeSample: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        let stroke = text.split(separator: " ").compactMap { pair -> PadPoint? in
            let numbers = pair.split(separator: ",").compactMap { Double($0) }
            return numbers.count == 2 ? PadPoint(x: numbers[0] / 1000, y: numbers[1] / 1000) : nil
        }
        guard let sample = ShapeSample(stroke: stroke) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "A saved drawing can't be read.")
        }
        self = sample
    }

    public func encode(to encoder: Encoder) throws {
        let text = points
            .map { "\(Int(($0.x * 1000).rounded())),\(Int(($0.y * 1000).rounded()))" }
            .joined(separator: " ")
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}
