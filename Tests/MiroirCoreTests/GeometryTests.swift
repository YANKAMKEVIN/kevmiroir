import XCTest
@testable import MiroirCore

final class GeometryTests: XCTestCase {
    func testLandscapeVideoInWideWindowIsPillarboxed() {
        let lb = Letterbox(frame: IntSize(width: 2340, height: 1080), viewWidth: 1000, viewHeight: 1000)
        XCTAssertEqual(lb.content.width, 1000, accuracy: 1e-9)
        XCTAssertEqual(lb.content.height, 1000 * 1080 / 2340, accuracy: 1e-9)
        XCTAssertEqual(lb.content.origin.x, 0)
        XCTAssertGreaterThan(lb.content.origin.y, 0)
    }

    func testPortraitVideoInWideWindowIsCentered() {
        let lb = Letterbox(frame: IntSize(width: 1080, height: 2340), viewWidth: 1600, viewHeight: 900)
        XCTAssertEqual(lb.content.height, 900, accuracy: 1e-9)
        XCTAssertEqual(lb.content.origin.x, (1600 - lb.content.width) / 2, accuracy: 1e-9)
    }

    func testViewToDeviceRoundTrip() throws {
        let frame = IntSize(width: 1080, height: 2340)
        let lb = Letterbox(frame: frame, viewWidth: 800, viewHeight: 1000)
        let n = NormalizedPoint(x: 0.25, y: 0.75)
        let p = lb.viewPoint(for: n)
        let pos = try XCTUnwrap(lb.devicePosition(fromView: p))
        XCTAssertEqual(pos.frameSize, frame)
        XCTAssertEqual(pos.point.x, Int((0.25 * 1079).rounded()))
        XCTAssertEqual(pos.point.y, Int((0.75 * 2339).rounded()))
    }

    func testClicksInBlackBarsAreIgnored() {
        let lb = Letterbox(frame: IntSize(width: 1080, height: 2340), viewWidth: 1600, viewHeight: 900)
        XCTAssertNil(lb.devicePosition(fromView: Vec2(x: 5, y: 450)))
        XCTAssertEqual(lb.normalizedClamped(fromView: Vec2(x: 5, y: 450)).x, 0)
    }

    func testDegenerateSizesDoNotCrash() {
        let lb = Letterbox(frame: IntSize(width: 0, height: 0), viewWidth: 100, viewHeight: 100)
        XCTAssertNil(lb.normalized(fromView: Vec2(x: 1, y: 1)))
        XCTAssertEqual(lb.normalizedClamped(fromView: Vec2(x: 1, y: 1)), NormalizedPoint(x: 0, y: 0))
    }

    func testNormalizedPointClampsToFrame() {
        XCTAssertEqual(NormalizedPoint(x: -1, y: 2).toDevice(IntSize(width: 100, height: 50)), IntPoint(x: 0, y: 49))
    }

    func testVecMath() {
        XCTAssertEqual(Vec2(x: 3, y: 4).length, 5)
        XCTAssertEqual(Vec2.zero.normalized, .zero)
        XCTAssertEqual((Vec2(x: 1, y: 1) + Vec2(x: 1, y: 0)) * 2, Vec2(x: 4, y: 2))
        XCTAssertEqual(Vec2(x: 1, y: 1) - Vec2(x: 1, y: 0), Vec2(x: 0, y: 1))
    }
}
