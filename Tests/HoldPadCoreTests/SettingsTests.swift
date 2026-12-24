import XCTest
@testable import HoldPadCore

final class SettingsTests: XCTestCase {
    private func read(_ text: String) throws -> PadSettings {
        try PadSettings.read(Data(text.utf8))
    }

    private func problem(in text: String) -> String? {
        do {
            _ = try read(text)
            return nil
        } catch {
            return (error as? SettingsProblem)?.message
        }
    }

    func testDefaultsSurviveSaving() throws {
        let settings = PadSettings()
        let copy = try PadSettings.read(settings.fileContents())
        XCTAssertEqual(copy.holdKey, .modifier(.rightOption))
        XCTAssertEqual(copy.buttons, settings.buttons)
        XCTAssertEqual(copy.shapes.map(\.name), settings.shapes.map(\.name))
        XCTAssertEqual(copy.shapes.map(\.action), settings.shapes.map(\.action))
    }

    func testAnythingLeftOutKeepsItsDefault() throws {
        let settings = try read(#"{ "holdKey": "fn", "leftEdge": "off" }"#)
        XCTAssertEqual(settings.holdKey, .modifier(.fn))
        XCTAssertEqual(settings.leftEdge, .off)
        XCTAssertEqual(settings.rightEdge, .volume)
        XCTAssertEqual(settings.buttons.count, 3)
        XCTAssertFalse(settings.layout.hasLeftSlider)
    }

    func testMistakesAreExplained() throws {
        XCTAssertEqual(
            problem(in: #"{ "holdKey": "fn" "#),
            "It isn't valid JSON. Look for a missing comma, quote or bracket.")
        XCTAssertEqual(
            problem(in: #"{ "holdKey": "capsLock" }"#),
            "The value of holdKey isn't one HoldPad knows.")
        XCTAssertEqual(
            problem(in: #"{ "buttons": [{ "title": "Copy", "action": { "type": "keys", "value": "cmd+banana" } }] }"#),
            "Button “Copy”: “cmd+banana” isn't a shortcut HoldPad can read. Write it like cmd+shift+4.")
        XCTAssertEqual(
            problem(in: #"{ "buttons": [{ "title": "Copy" }] }"#),
            "“action” is missing from buttons, item 1.")
    }

    func testTooManyButtonsAndRepeatedShapesAreRefused() throws {
        var settings = PadSettings()
        settings.buttons = Array(repeating: settings.buttons[0], count: 9)
        XCTAssertThrowsError(try PadSettings.read(settings.fileContents()))

        settings = PadSettings()
        settings.shapes.append(settings.shapes[0])
        XCTAssertThrowsError(try PadSettings.read(settings.fileContents()))
    }
}

final class KeyComboTests: XCTestCase {
    func testReadsShortcuts() throws {
        let screenshot = try XCTUnwrap(KeyCombo("cmd+shift+4"))
        XCTAssertEqual(screenshot.modifiers, [.command, .shift])
        XCTAssertEqual(screenshot.keyCode, 21)
        XCTAssertEqual(KeyCombo(" Ctrl + Up "), KeyCombo("control+up"))
        XCTAssertEqual(KeyCombo("space")?.modifiers, [])
    }

    func testRefusesWhatItCannotPress() {
        for text in ["", "cmd", "cmd+", "+4", "hyper+4", "cmd+shift+banana"] {
            XCTAssertNil(KeyCombo(text), text)
        }
    }
}

final class HoldKeyTests: XCTestCase {
    func testTellsLeftFromRight() {
        XCTAssertTrue(ModifierKey.rightOption.isHeldAlone(in: 0x8_0040))
        XCTAssertFalse(ModifierKey.rightOption.isHeldAlone(in: 0x8_0020))
        XCTAssertFalse(ModifierKey.rightOption.isHeldAlone(in: 0))
    }

    func testStaysOutOfOrdinaryShortcuts() {
        let optionAndCommand: UInt64 = 0x8_0040 | 0x10_0008
        XCTAssertFalse(ModifierKey.rightOption.isHeldAlone(in: optionAndCommand))
    }

    func testAnyKeyCanBeChosen() {
        XCTAssertEqual(HoldKey(name: "space"), .typing(49))
        XCTAssertEqual(HoldKey(keyCode: 61), .modifier(.rightOption))
        for code in UInt16(0)..<128 {
            guard let key = HoldKey(keyCode: code) else {
                XCTAssertEqual(code, 57, "only Caps Lock should be refused")
                continue
            }
            XCTAssertEqual(HoldKey(name: key.name), key, "\(key.name) should survive saving")
        }
        XCTAssertNil(HoldKey(name: "capsLock"))
        XCTAssertNil(HoldKey(name: "key57"))
    }
}

final class LongPressTests: XCTestCase {
    private var press = LongPress()

    override func setUp() {
        press = LongPress()
    }

    func testQuickTapStillTypes() {
        XCTAssertEqual(press.keyDown(isRepeat: false, hasModifiers: false), .keepBack)
        XCTAssertEqual(press.keyUp(), .typeThenPass)
        XCTAssertFalse(press.timerEnded())
    }

    func testLongPressOpensThePadAndTypesNothing() {
        XCTAssertEqual(press.keyDown(isRepeat: false, hasModifiers: false), .keepBack)
        XCTAssertEqual(press.keyDown(isRepeat: true, hasModifiers: false), .swallow)
        XCTAssertTrue(press.timerEnded())
        XCTAssertTrue(press.isHeld)
        XCTAssertEqual(press.keyDown(isRepeat: true, hasModifiers: false), .swallow)
        XCTAssertEqual(press.keyUp(), .release)
    }

    func testFastTypingKeepsItsOrder() {
        _ = press.keyDown(isRepeat: false, hasModifiers: false)
        XCTAssertEqual(press.otherKeyDown(), .typeThenPass)
        XCTAssertFalse(press.timerEnded())
        XCTAssertEqual(press.keyUp(), .pass)
    }

    func testShortcutsAreLeftAlone() {
        XCTAssertEqual(press.keyDown(isRepeat: false, hasModifiers: true), .pass)
        XCTAssertEqual(press.keyDown(isRepeat: true, hasModifiers: true), .pass)
        XCTAssertEqual(press.keyUp(), .pass)
    }

    func testAMissedReleaseIsNoticedAtTheNextPress() {
        _ = press.keyDown(isRepeat: false, hasModifiers: false)
        _ = press.timerEnded()
        XCTAssertEqual(press.keyDown(isRepeat: false, hasModifiers: false), .releaseThenKeepBack)
        XCTAssertEqual(press.keyUp(), .typeThenPass)
    }
}

final class NowPlayingTests: XCTestCase {
    private func read(_ text: String) -> NowPlaying? {
        NowPlaying.read(Data(text.utf8))
    }

    func testReadsWhatIsPlaying() {
        let track = read(#"{"title":" Song ","artist":"Band","rate":1}"#)
        XCTAssertEqual(track?.title, "Song")
        XCTAssertEqual(track?.artist, "Band")
        XCTAssertEqual(track?.isPlaying, true)
        XCTAssertNil(read(#"{"title":"Video","artist":"","rate":1.5}"#)?.artist)
    }

    func testKeepsAPausedTrack() {
        let track = read(#"{"title":"Song","artist":"Band","rate":0}"#)
        XCTAssertEqual(track?.title, "Song")
        XCTAssertEqual(track?.isPlaying, false)
    }

    func testShowsNothingWhenThereIsNoTrack() {
        XCTAssertNil(read(#"{"title":"","artist":"","rate":1}"#))
        XCTAssertNil(read("{}"))
        XCTAssertNil(read(""))
    }
}

final class ActionSummaryTests: XCTestCase {
    func testActionsReadAsPlainWords() {
        XCTAssertEqual(PadAction(.keys, "cmd+shift+4").summary, "Press ⇧⌘4")
        XCTAssertEqual(PadAction(.keys, "ctrl + up").summary, "Press ⌃Up")
        XCTAssertEqual(PadAction(.media, "playPause").summary, "Play or pause")
        XCTAssertEqual(PadAction(.open, "Safari").summary, "Open Safari")
    }
}
