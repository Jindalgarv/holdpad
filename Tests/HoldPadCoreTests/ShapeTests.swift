import XCTest
@testable import HoldPadCore

final class ShapeTests: XCTestCase {
    private let starters = StarterShapes.all
    private let vShape = [PadPoint(x: 0.30, y: 0.70), PadPoint(x: 0.45, y: 0.20), PadPoint(x: 0.60, y: 0.70)]
    private let line = [PadPoint(x: 0.3, y: 0.5), PadPoint(x: 0.7, y: 0.5)]

    /// A circle that can start anywhere, run either way and stop short of closing.
    private func circle(
        x: Double = 0.5, y: Double = 0.4, radius: Double = 0.2, start: Double = 0, direction: Double = 1, gap: Double = 0
    ) -> [PadPoint] {
        (0...40).map { step in
            let angle = start + direction * Double(step) / 40 * (2 * Double.pi - gap)
            return PadPoint(x: x + radius * sin(angle) / PadPoint.aspect, y: y + radius * cos(angle))
        }
    }

    private func match(_ stroke: [PadPoint]) throws -> String? {
        let sample = try XCTUnwrap(ShapeSample(stroke: stroke))
        return ShapeMatcher.match(sample, among: starters)?.name
    }

    func testStartersAreReadable() {
        XCTAssertEqual(starters.map(\.name), ["Circle", "Z"])
        XCTAssertEqual(starters.map(\.samples.count), [1, 1])
    }

    func testCircleMatchesFromAnyStartInEitherDirection() throws {
        XCTAssertEqual(try match(circle()), "Circle")
        XCTAssertEqual(try match(circle(x: 0.4, y: 0.5, radius: 0.15, start: .pi, direction: -1, gap: 0.4)), "Circle")
    }

    func testSizePlaceAndSlightTiltDoNotMatter() throws {
        let tilted = [
            PadPoint(x: 0.25, y: 0.70), PadPoint(x: 0.70, y: 0.76),
            PadPoint(x: 0.30, y: 0.14), PadPoint(x: 0.75, y: 0.20),
        ]
        XCTAssertEqual(try match(tilted), "Z")
    }

    func testOtherDrawingsMatchNothing() throws {
        let mirroredZ = [
            PadPoint(x: 0.65, y: 0.7), PadPoint(x: 0.35, y: 0.7),
            PadPoint(x: 0.65, y: 0.2), PadPoint(x: 0.35, y: 0.2),
        ]
        XCTAssertNil(try match(mirroredZ))
        XCTAssertNil(try match(line))
        XCTAssertNil(try match(vShape))
    }

    func testAnUnclearChoiceMatchesNothing() throws {
        let sample = try XCTUnwrap(ShapeSample(stroke: vShape))
        let twins = ["A", "B"].map { PadShape(name: $0, action: PadAction(.keys, "cmd+z"), samples: [sample]) }
        XCTAssertNil(ShapeMatcher.match(sample, among: twins))
        XCTAssertNil(ShapeMatcher.match(sample, among: []))
    }

    func testStrokesWithNothingToReadAreRefused() {
        XCTAssertNil(ShapeSample(stroke: []))
        XCTAssertNil(ShapeSample(stroke: [PadPoint(x: 0.5, y: 0.5)]))
        XCTAssertNil(ShapeSample(stroke: Array(repeating: PadPoint(x: 0.5, y: 0.5), count: 9)))
        XCTAssertNil(ShapeSample(stroke: [PadPoint(x: .nan, y: 0.5), PadPoint(x: 0.5, y: 0.5)]))
    }

    func testDrawingsSurviveSaving() throws {
        for stroke in [circle(), vShape] {
            let sample = try XCTUnwrap(ShapeSample(stroke: stroke))
            let copy = try JSONDecoder().decode([ShapeSample].self, from: JSONEncoder().encode([sample]))
            XCTAssertGreaterThan(ShapeMatcher.score(sample, copy[0]), 0.99)
        }
    }

    func testTeachingNeedsThreeSimilarDrawings() {
        var teacher = ShapeTeacher(otherShapes: starters)
        let second = [PadPoint(x: 0.32, y: 0.66), PadPoint(x: 0.45, y: 0.22), PadPoint(x: 0.60, y: 0.72)]
        XCTAssertEqual(teacher.add(vShape), .accepted)
        XCTAssertEqual(teacher.add(line), .different)
        XCTAssertEqual(teacher.add([]), .unreadable)
        XCTAssertEqual(teacher.add(second), .accepted)
        XCTAssertEqual(teacher.add(vShape), .finished)
        XCTAssertTrue(teacher.isFinished)
        XCTAssertEqual(teacher.samples.count, 3)
    }

    func testTeachingRefusesAShapeThatAlreadyExists() {
        var teacher = ShapeTeacher(otherShapes: starters)
        XCTAssertEqual(teacher.add(circle()), .clashes(with: "Circle"))
    }
}
