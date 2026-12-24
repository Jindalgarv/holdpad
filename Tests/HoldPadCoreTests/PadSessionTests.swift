import XCTest
@testable import HoldPadCore

final class PadSessionTests: XCTestCase {
    private let layout = PadLayout(buttonCount: 3)
    private var session = PadSession()

    override func setUp() {
        session = PadSession()
    }

    private func touch(_ x: Double, _ y: Double, id: Int = 1, device: Int = 1, at time: Double = 0) -> [PadEvent] {
        session.update([PadTouch(id: id, point: PadPoint(x: x, y: y))], device: device, at: time)
    }

    private func lift(device: Int = 1, at time: Double = 0.1) -> [PadEvent] {
        session.update([], device: device, at: time)
    }

    func testNothingHappensUntilTheKeyIsHeld() {
        XCTAssertEqual(touch(0.95, 0.3), [])
        XCTAssertEqual(touch(0.95, 0.6), [])
        XCTAssertFalse(session.holdsPointer)
        XCTAssertFalse(session.blocksClicks)
    }

    func testSliderFollowsTheFinger() {
        session.keyDown(layout: layout)
        XCTAssertEqual(touch(0.95, 0.30), [.sliderBegan(.right)])
        XCTAssertEqual(touch(0.95, 0.31), [], "a resting finger shouldn't drift the level")
        XCTAssertEqual(touch(0.95, 0.32), [], "the level shouldn't jump when the slide starts")
        guard case .sliderMoved(.right, let change)? = touch(0.95, 0.39).first else {
            return XCTFail("expected the slider to move")
        }
        XCTAssertEqual(change, 0.1, accuracy: 0.0001)
        XCTAssertTrue(session.holdsPointer)
        XCTAssertEqual(lift(), [.sliderEnded(.right)])
        XCTAssertFalse(session.holdsPointer)
    }

    func testSliderKeepsTheFingerThatStartedOnIt() {
        session.keyDown(layout: layout)
        _ = touch(0.05, 0.3)
        _ = touch(0.05, 0.4)
        guard case .sliderMoved(.left, _)? = touch(0.40, 0.95).first else {
            return XCTFail("the slider should keep following the finger outside its strip")
        }
    }

    func testTapPressesTheButtonUnderTheFinger() {
        session.keyDown(layout: layout)
        XCTAssertEqual(touch(0.5, 0.9), [.buttonHighlighted(1)])
        XCTAssertTrue(session.blocksClicks)
        XCTAssertEqual(lift(), [.buttonPressed(1)])
    }

    func testSlidingOffAButtonCancelsIt() {
        session.keyDown(layout: layout)
        _ = touch(0.5, 0.9)
        XCTAssertEqual(touch(0.5, 0.5), [.buttonHighlighted(nil)])
        XCTAssertEqual(lift(), [.cancelled])
    }

    func testLongPressDoesNotPressAButton() {
        session.keyDown(layout: layout)
        _ = touch(0.5, 0.9, at: 0)
        XCTAssertEqual(lift(at: 1.5), [.cancelled])
    }

    func testRestingFingerDoesNotPressAButton() {
        _ = touch(0.5, 0.9)
        session.keyDown(layout: layout)
        XCTAssertEqual(touch(0.5, 0.9), [.buttonHighlighted(1)])
        XCTAssertEqual(lift(), [.cancelled])
        // The next tap is a real one, even if the trackpad reuses the finger's number.
        _ = touch(0.5, 0.9)
        XCTAssertEqual(lift(), [.buttonPressed(1)])
    }

    func testDrawingEndsWhenTheFingerLifts() {
        session.keyDown(layout: layout)
        XCTAssertEqual(touch(0.3, 0.6), [])
        XCTAssertFalse(session.blocksClicks)
        _ = touch(0.4, 0.5)
        XCTAssertTrue(session.blocksClicks)
        _ = touch(0.5, 0.3)
        let expected = [PadPoint(x: 0.3, y: 0.6), PadPoint(x: 0.4, y: 0.5), PadPoint(x: 0.5, y: 0.3)]
        XCTAssertEqual(lift(), [.strokeEnded(expected)])
    }

    func testReleasingTheKeyAlsoEndsADrawing() {
        session.keyDown(layout: layout)
        _ = touch(0.3, 0.6)
        _ = touch(0.5, 0.3)
        XCTAssertEqual(session.keyUp(), [.strokeEnded([PadPoint(x: 0.3, y: 0.6), PadPoint(x: 0.5, y: 0.3)])])
        XCTAssertFalse(session.holdsPointer)
    }

    func testReleasingTheKeyDoesNotPressAButton() {
        session.keyDown(layout: layout)
        _ = touch(0.5, 0.9)
        XCTAssertEqual(session.keyUp(), [.cancelled])
    }

    func testTapInTheMiddleIsLeftAlone() {
        session.keyDown(layout: layout)
        XCTAssertEqual(touch(0.5, 0.5), [])
        XCTAssertFalse(session.blocksClicks)
        XCTAssertEqual(lift(), [])
    }

    func testTinyScratchIsIgnored() {
        session.keyDown(layout: layout)
        _ = touch(0.50, 0.50)
        _ = touch(0.55, 0.50)
        XCTAssertEqual(lift(), [.cancelled])
    }

    func testSecondFingerHandsTheGestureToMacOS() {
        session.keyDown(layout: layout)
        _ = touch(0.95, 0.3)
        let two = [PadTouch(id: 1, point: PadPoint(x: 0.95, y: 0.3)), PadTouch(id: 2, point: PadPoint(x: 0.6, y: 0.3))]
        XCTAssertEqual(session.update(two, device: 1, at: 0), [.cancelled])
        XCTAssertFalse(session.holdsPointer)
        XCTAssertEqual(touch(0.95, 0.5), [], "one finger left over shouldn't start a slide")
        XCTAssertEqual(lift(), [])
        XCTAssertEqual(touch(0.95, 0.3), [.sliderBegan(.right)])
    }

    func testASecondTrackpadCannotInterrupt() {
        session.keyDown(layout: layout)
        _ = touch(0.95, 0.3, device: 1)
        XCTAssertEqual(touch(0.5, 0.5, device: 2), [])
        XCTAssertEqual(lift(device: 2), [])
        XCTAssertEqual(lift(device: 1), [.sliderEnded(.right)])
    }

    func testAFingerSwappedBetweenFramesEndsTheFirstOne() {
        session.keyDown(layout: layout)
        _ = touch(0.95, 0.3, id: 1)
        XCTAssertEqual(touch(0.05, 0.3, id: 2), [.sliderEnded(.right)])
        XCTAssertEqual(touch(0.05, 0.3, id: 2), [.sliderBegan(.left)])
    }
}

final class PadLayoutTests: XCTestCase {
    func testZones() {
        let layout = PadLayout(buttonCount: 3)
        XCTAssertEqual(layout.zone(at: PadPoint(x: 0.02, y: 0.95)), .button(0), "buttons win in the corners")
        XCTAssertEqual(layout.zone(at: PadPoint(x: 1.0, y: 1.0)), .button(2))
        XCTAssertEqual(layout.zone(at: PadPoint(x: 0.02, y: 0.5)), .slider(.left))
        XCTAssertEqual(layout.zone(at: PadPoint(x: 0.98, y: 0.5)), .slider(.right))
        XCTAssertEqual(layout.zone(at: PadPoint(x: 0.5, y: 0.5)), .canvas)
    }

    func testUnusedZonesBecomeDrawingSpace() {
        let layout = PadLayout(buttonCount: 0, hasLeftSlider: false, hasRightSlider: false)
        XCTAssertEqual(layout.zone(at: PadPoint(x: 0.02, y: 0.95)), .canvas)
        XCTAssertEqual(layout.zone(at: PadPoint(x: 0.98, y: 0.5)), .canvas)
    }
}
