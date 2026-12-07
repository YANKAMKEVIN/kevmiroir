import XCTest
@testable import MiroirCore

final class StreamDemuxerTests: XCTestCase {
    func header(_ ptsFlags: UInt64, _ len: UInt32) -> [UInt8] {
        var w = ByteWriter(); w.u64(ptsFlags); w.u32(len); return w.bytes
    }
    func session(_ w: UInt32, _ h: UInt32, resized: Bool = false) -> [UInt8] {
        var b = ByteWriter(); b.u32(0x8000_0000 | (resized ? 1 : 0)); b.u32(w); b.u32(h); return b.bytes
    }

    func testFullVideoSequence() throws {
        var d = StreamDemuxer()
        var bytes: [UInt8] = [0x68, 0x32, 0x36, 0x34]
        bytes += session(1080, 2340)
        bytes += header(1 << 62, 3) + [1, 2, 3]
        bytes += header((1 << 61) | 16_666, 2) + [9, 9]
        bytes += header(33_333, 1) + [7]
        let events = try d.feed(bytes)
        XCTAssertEqual(events, [
            .codec(.h264),
            .session(size: IntSize(width: 1080, height: 2340), clientResized: false),
            .config([1, 2, 3]),
            .frame(StreamPacket(ptsMicroseconds: 16_666, isKeyFrame: true, data: [9, 9])),
            .frame(StreamPacket(ptsMicroseconds: 33_333, isKeyFrame: false, data: [7])),
        ])
    }

    func testByteByByteFeedingGivesSameResult() throws {
        var bytes: [UInt8] = [0x68, 0x32, 0x36, 0x35]
        bytes += session(2340, 1080, resized: true)
        bytes += header(5, 4) + [1, 2, 3, 4]
        var whole = StreamDemuxer()
        let expected = try whole.feed(bytes)
        var d = StreamDemuxer()
        var got: [StreamEvent] = []
        for b in bytes { got += try d.feed([b]) }
        XCTAssertEqual(got, expected)
        XCTAssertEqual(got[1], .session(size: IntSize(width: 2340, height: 1080), clientResized: true))
    }

    func testRotationMidStream() throws {
        var d = StreamDemuxer()
        _ = try d.feed([0x68, 0x32, 0x36, 0x34] + session(1080, 2340))
        XCTAssertEqual(try d.feed(session(2340, 1080)), [.session(size: IntSize(width: 2340, height: 1080), clientResized: false)])
    }

    func testDisabledAndErrorCodes() throws {
        var a = StreamDemuxer()
        XCTAssertEqual(try a.feed([0, 0, 0, 0, 1, 2, 3]), [.disabled])
        var b = StreamDemuxer()
        XCTAssertEqual(try b.feed([0, 0, 0, 1]), [.configurationError])
    }

    func testAudioRawCodec() throws {
        var d = StreamDemuxer()
        XCTAssertEqual(try d.feed([0x00, 0x72, 0x61, 0x77]), [.codec(.raw)])
    }

    func testRejectsEmptyAndHugePackets() {
        var a = StreamDemuxer()
        XCTAssertThrowsError(try a.feed([0x68, 0x32, 0x36, 0x34] + header(1, 0)))
        var b = StreamDemuxer()
        XCTAssertThrowsError(try b.feed([0x68, 0x32, 0x36, 0x34] + header(1, 0xFFFF_FFFF)))
        var c = StreamDemuxer()
        XCTAssertThrowsError(try c.feed([0x68, 0x32, 0x36, 0x34] + session(0, 10)))
    }

    func testManyPacketsKeepBufferBounded() throws {
        var d = StreamDemuxer()
        _ = try d.feed([0x68, 0x32, 0x36, 0x34])
        var count = 0
        for i in 0..<5_000 {
            count += try d.feed(header(UInt64(i), 512) + [UInt8](repeating: 1, count: 512)).count
        }
        XCTAssertEqual(count, 5_000)
    }

    func testCodecIdentifiers() {
        XCTAssertEqual(StreamCodec(id: 0x6F70_7573), .opus)
        XCTAssertEqual(StreamCodec(id: 0x0061_6163), .aac)
        XCTAssertEqual(StreamCodec(id: 0x666C_6143), .flac)
        XCTAssertEqual(StreamCodec(id: 0x0061_7631), .av1)
        XCTAssertEqual(StreamCodec(id: 42), .unknown(42))
        XCTAssertEqual(StreamCodec.h265.serverName, "h265")
        XCTAssertNil(StreamCodec.unknown(1).serverName)
    }

    func testDeviceMetaName() {
        var b = Array("SM-S921B".utf8); b += [UInt8](repeating: 0, count: 64 - b.count)
        XCTAssertEqual(DeviceMeta.parseName(b), "SM-S921B")
    }
}
