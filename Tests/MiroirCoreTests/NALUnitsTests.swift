import XCTest
@testable import MiroirCore

final class NALUnitsTests: XCTestCase {
    let sps: [UInt8] = [0x67, 0x42, 0x00, 0x1F]
    let pps: [UInt8] = [0x68, 0xCE, 0x3C, 0x80]
    let idr: [UInt8] = [0x65, 0x88, 0x84, 0x00, 0x10]
    let slice: [UInt8] = [0x41, 0x9A, 0x02]

    func testSplitHandlesThreeAndFourByteStartCodes() {
        let stream: [UInt8] = [0, 0, 0, 1] + sps + [0, 0, 1] + pps + [0, 0, 0, 1] + idr
        XCTAssertEqual(AnnexB.split(stream).map(\.bytes), [sps, pps, idr])
    }

    func testIDRWithTrailingZeroInsidePayloadIsKept() {
        // L'IDR contient un 0x00 final légitime (…0x10 puis rien) ; un 0 de fin est du bourrage.
        let stream: [UInt8] = [0, 0, 1] + idr + [0]
        XCTAssertEqual(AnnexB.split(stream).map(\.bytes), [idr])
    }

    func testNoStartCodeGivesNothing() {
        XCTAssertEqual(AnnexB.split([1, 2, 3, 4]), [])
    }

    func testLengthPrefixed() {
        XCTAssertEqual(AnnexB.lengthPrefixed([NALUnit(bytes: slice)]), [0, 0, 0, 3] + slice)
    }

    func testTypes() {
        XCTAssertEqual(NALUnit(bytes: sps).type(for: .h264), 7)
        XCTAssertEqual(NALUnit(bytes: [0x40, 0x01]).type(for: .h265), 32) // VPS
        XCTAssertEqual(NALUnit(bytes: [0x42, 0x01]).type(for: .h265), 33) // SPS
        XCTAssertEqual(NALUnit(bytes: []).type(for: .h264), 0xFF)
    }

    func testParameterSetsH265NeedsVPS() {
        let units = [NALUnit(bytes: [0x42, 0x01, 1]), NALUnit(bytes: [0x44, 0x01, 2])]
        XCTAssertNil(ParameterSets.extract(from: units, codec: .h265))
        let full = [NALUnit(bytes: [0x40, 0x01, 0])] + units
        XCTAssertEqual(ParameterSets.extract(from: full, codec: .h265)?.ordered.count, 3)
    }

    func testAssemblerWaitsForConfigThenSignalsFormatChanges() {
        var a = VideoPacketAssembler(codec: .h264)
        XCTAssertNil(a.frame(StreamPacket(ptsMicroseconds: 0, isKeyFrame: false, data: [0, 0, 1] + slice)), "pas encore de SPS/PPS")
        a.config([0, 0, 0, 1] + sps + [0, 0, 0, 1] + pps)
        let first = a.frame(StreamPacket(ptsMicroseconds: 1, isKeyFrame: true, data: [0, 0, 0, 1] + idr))
        XCTAssertEqual(first?.newParameterSets, ParameterSets(sps: sps, pps: pps))
        XCTAssertEqual(first?.sample, [0, 0, 0, 5] + idr)
        XCTAssertEqual(first?.isKeyFrame, true)
        let second = a.frame(StreamPacket(ptsMicroseconds: 2, isKeyFrame: false, data: [0, 0, 1] + slice))
        XCTAssertNil(second?.newParameterSets)
        // Même config renvoyée (ex. après reset) : pas de reconstruction inutile.
        a.config([0, 0, 1] + sps + [0, 0, 1] + pps)
        XCTAssertNil(a.frame(StreamPacket(ptsMicroseconds: 3, isKeyFrame: true, data: [0, 0, 1] + idr))?.newParameterSets)
        // Rotation : nouveau SPS → reconstruction.
        let sps2: [UInt8] = [0x67, 0x64, 0x00, 0x28]
        a.config([0, 0, 1] + sps2 + [0, 0, 1] + pps)
        XCTAssertEqual(a.frame(StreamPacket(ptsMicroseconds: 4, isKeyFrame: true, data: [0, 0, 1] + idr))?.newParameterSets?.sps, sps2)
    }

    func testAssemblerStripsInlineParameterSets() {
        var a = VideoPacketAssembler(codec: .h264)
        let out = a.frame(StreamPacket(ptsMicroseconds: 0, isKeyFrame: true, data: [0, 0, 1] + sps + [0, 0, 1] + pps + [0, 0, 1] + idr))
        XCTAssertEqual(out?.sample, [0, 0, 0, 5] + idr)
        XCTAssertNotNil(out?.newParameterSets)
    }
}
