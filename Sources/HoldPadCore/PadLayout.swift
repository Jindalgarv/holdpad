/// A position on the trackpad. x and y run from 0 to 1, with 0,0 at the bottom left.
public struct PadPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    /// How much wider than tall a trackpad is. Without this, a circle would look like an oval.
    public static let aspect = 1.6

    /// Distance measured in trackpad heights.
    func distance(to other: PadPoint) -> Double {
        let dx = (x - other.x) * PadPoint.aspect
        let dy = y - other.y
        return (dx * dx + dy * dy).squareRoot()
    }
}

/// One finger on the trackpad.
public struct PadTouch: Equatable, Sendable {
    public var id: Int
    public var point: PadPoint

    public init(id: Int, point: PadPoint) {
        self.id = id
        self.point = point
    }
}

public enum PadEdge: String, Equatable, Sendable {
    case left, right
}

/// What a finger controls, decided by where it lands.
public enum PadZone: Equatable, Sendable {
    case button(Int)
    case slider(PadEdge)
    case canvas
}

/// Where the buttons, sliders and drawing area are.
public struct PadLayout: Equatable, Sendable {
    /// Height of the button strip at the top.
    public static let stripHeight = 0.22
    /// Width of each slider.
    public static let edgeWidth = 0.10

    public var buttonCount: Int
    public var hasLeftSlider: Bool
    public var hasRightSlider: Bool

    public init(buttonCount: Int, hasLeftSlider: Bool = true, hasRightSlider: Bool = true) {
        self.buttonCount = buttonCount
        self.hasLeftSlider = hasLeftSlider
        self.hasRightSlider = hasRightSlider
    }

    public func zone(at point: PadPoint) -> PadZone {
        if buttonCount > 0, point.y >= 1 - PadLayout.stripHeight {
            let index = Int(point.x * Double(buttonCount))
            return .button(min(max(index, 0), buttonCount - 1))
        }
        if hasLeftSlider, point.x <= PadLayout.edgeWidth { return .slider(.left) }
        if hasRightSlider, point.x >= 1 - PadLayout.edgeWidth { return .slider(.right) }
        return .canvas
    }
}
