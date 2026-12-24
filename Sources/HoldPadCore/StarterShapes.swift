import Foundation

/// Two shapes that work straight after installing.
enum StarterShapes {
    static var all: [PadShape] {
        [
            shape("Circle", PadAction(.keys, "cmd+shift+4"), circle),
            shape("Z", PadAction(.keys, "cmd+z"), [
                PadPoint(x: 0.35, y: 0.7), PadPoint(x: 0.65, y: 0.7),
                PadPoint(x: 0.35, y: 0.2), PadPoint(x: 0.65, y: 0.2),
            ]),
        ]
    }

    private static func shape(_ name: String, _ action: PadAction, _ stroke: [PadPoint]) -> PadShape {
        PadShape(name: name, action: action, samples: [ShapeSample(stroke: stroke)].compactMap { $0 })
    }

    private static var circle: [PadPoint] {
        (0...48).map { step in
            let angle = Double(step) / 48 * 2 * Double.pi
            return PadPoint(x: 0.5 + 0.25 * sin(angle) / PadPoint.aspect, y: 0.45 + 0.25 * cos(angle))
        }
    }
}
