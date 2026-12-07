import XCTest
@testable import MiroirCore

final class ControlMessageTests: XCTestCase {
    let frame = IntSize(width: 1080, height: 2340)

    func testInjectKeycodeLayoutMatchesServer() {
        let bytes = ControlMessage.injectKeycode(action: .up, keycode: .enter, repeatCount: 5, metaState: [.shiftOn, .metaOn]).encode()
        XCTAssertEqual(bytes, [0, 1, 0, 0, 0, 66, 0, 0, 0, 5, 0, 1, 0, 1])
        XCTAssertEqual(bytes.count, 14)
    }

    func testInjectTextIsLengthPrefixedUTF8() {
        XCTAssertEqual(ControlMessage.injectText("été").encode(), [1, 0, 0, 0, 5, 0xC3, 0xA9, 0x74, 0xC3, 0xA9])
    }

    func testInjectTextTruncatesWithoutSplittingCharacters() {
        let long = String(repeating: "é", count: 200) // 400 octets
        let bytes = ControlMessage.injectText(long).encode()
        let len = Int(bytes[1]) << 24 | Int(bytes[2]) << 16 | Int(bytes[3]) << 8 | Int(bytes[4])
        XCTAssertEqual(len, 300)
        XCTAssertNotNil(String(bytes: bytes[5...], encoding: .utf8))
    }

    func testInjectTouchIs32BytesWithBigEndianFields() {
        let msg = ControlMessage.injectTouch(action: .down, pointerID: 0x1234_5678_9ABC_DEF0,
                                             position: DevicePosition(point: IntPoint(x: 100, y: 200), frameSize: frame),
                                             pressure: 1, actionButton: 1, buttons: 1)
        let b = msg.encode()
        XCTAssertEqual(b.count, 32)
        XCTAssertEqual(b[0], 2)
        XCTAssertEqual(b[1], 0)
        XCTAssertEqual(Array(b[2..<10]), [0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, 0xDE, 0xF0])
        XCTAssertEqual(Array(b[10..<14]), [0, 0, 0, 100])
        XCTAssertEqual(Array(b[14..<18]), [0, 0, 0, 200])
        XCTAssertEqual(Array(b[18..<20]), [0x04, 0x38]) // 1080
        XCTAssertEqual(Array(b[20..<22]), [0x09, 0x24]) // 2340
        XCTAssertEqual(Array(b[22..<24]), [0xFF, 0xFF]) // pression 1.0
        XCTAssertEqual(Array(b[24..<32]), [0, 0, 0, 1, 0, 0, 0, 1])
    }

    func testMousePointerIsMinusOne() {
        let b = ControlMessage.injectTouch(action: .move, pointerID: PointerID.mouse,
                                           position: DevicePosition(point: IntPoint(x: 0, y: 0), frameSize: frame), pressure: 0).encode()
        XCTAssertEqual(Array(b[2..<10]), Array(repeating: 0xFF, count: 8))
        XCTAssertEqual(Array(b[22..<24]), [0, 0])
    }

    func testScrollIs21BytesAndScaledBy16() {
        let b = ControlMessage.injectScroll(position: DevicePosition(point: IntPoint(x: 1, y: 2), frameSize: frame),
                                            horizontal: 0, vertical: 16).encode()
        XCTAssertEqual(b.count, 21)
        XCTAssertEqual(b[0], 3)
        XCTAssertEqual(Array(b[13..<15]), [0, 0])
        XCTAssertEqual(Array(b[15..<17]), [0x7F, 0xFF])
        let neg = ControlMessage.injectScroll(position: DevicePosition(point: IntPoint(x: 1, y: 2), frameSize: frame),
                                              horizontal: -16, vertical: -40).encode()
        XCTAssertEqual(Array(neg[13..<15]), [0x80, 0x00])
        XCTAssertEqual(Array(neg[15..<17]), [0x80, 0x00], "borné à -1")
    }

    func testSimpleMessages() {
        XCTAssertEqual(ControlMessage.backOrScreenOn(action: .down).encode(), [4, 0])
        XCTAssertEqual(ControlMessage.expandNotificationPanel.encode(), [5])
        XCTAssertEqual(ControlMessage.expandSettingsPanel.encode(), [6])
        XCTAssertEqual(ControlMessage.collapsePanels.encode(), [7])
        XCTAssertEqual(ControlMessage.getClipboard(copyKey: 1).encode(), [8, 1])
        XCTAssertEqual(ControlMessage.setDisplayPower(on: false).encode(), [10, 0])
        XCTAssertEqual(ControlMessage.rotateDevice.encode(), [11])
        XCTAssertEqual(ControlMessage.resetVideo.encode(), [17])
    }

    func testSetClipboard() {
        let b = ControlMessage.setClipboard(sequence: 7, text: "ok", paste: true).encode()
        XCTAssertEqual(b, [9, 0, 0, 0, 0, 0, 0, 0, 7, 1, 0, 0, 0, 2, 0x6F, 0x6B])
    }

    func testStartAppUsesOneByteLength() {
        XCTAssertEqual(ControlMessage.startApp(name: "abc").encode(), [16, 3, 0x61, 0x62, 0x63])
    }

    func testFixedPoint() {
        XCTAssertEqual(FixedPoint.u16(0), 0)
        XCTAssertEqual(FixedPoint.u16(0.5), 0x8000)
        XCTAssertEqual(FixedPoint.u16(2), 0xFFFF)
        XCTAssertEqual(FixedPoint.i16(-1), Int16.min)
        XCTAssertEqual(FixedPoint.i16(0.5), 0x4000)
    }

    func testCoordinatesAreClampedIntoInt32() {
        let b = ControlMessage.injectTouch(action: .move, pointerID: 1,
                                           position: DevicePosition(point: IntPoint(x: Int(Int64.max), y: -5), frameSize: IntSize(width: 70000, height: 1)),
                                           pressure: 1).encode()
        XCTAssertEqual(Array(b[10..<14]), [0x7F, 0xFF, 0xFF, 0xFF])
        XCTAssertEqual(Array(b[14..<18]), [0xFF, 0xFF, 0xFF, 0xFB])
        XCTAssertEqual(Array(b[18..<20]), [0xFF, 0xFF])
    }
}

final class DeviceMessageTests: XCTestCase {
    func testClipboardSplitAcrossReads() throws {
        var p = DeviceMessageParser()
        XCTAssertEqual(try p.feed([0, 0, 0]), [])
        XCTAssertEqual(try p.feed([0, 3, 0x61]), [])
        XCTAssertEqual(try p.feed([0x62, 0x63, 1, 0, 0, 0, 0, 0, 0, 0, 9]), [.clipboard("abc"), .ackClipboard(sequence: 9)])
    }

    func testUhidOutput() throws {
        var p = DeviceMessageParser()
        XCTAssertEqual(try p.feed([2, 0, 1, 0, 2, 0xAA, 0xBB]), [.uhidOutput(id: 1, data: [0xAA, 0xBB])])
    }

    func testUnknownTypeThrows() {
        var p = DeviceMessageParser()
        XCTAssertThrowsError(try p.feed([42]))
    }

    func testOversizedClipboardThrows() {
        var p = DeviceMessageParser()
        XCTAssertThrowsError(try p.feed([0, 0x7F, 0, 0, 0]))
    }
}
