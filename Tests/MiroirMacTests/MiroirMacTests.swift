import CryptoKit
import XCTest
@testable import MiroirCore
@testable import MiroirMac

final class MiroirMacTests: XCTestCase {
    /// Le module téléphone embarqué doit être exactement scrcpy-server v5.0.1 officiel.
    @MainActor
    func testBundledServerIsPinnedRelease() throws {
        let url = try XCTUnwrap(MirrorSession.bundledServerURL)
        let digest = SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(digest, "764eb6f79811d5211fe9df341120882ba9994c7a61b897d7bf3fb662e53bc536")
        XCTAssertEqual(ServerCommand.serverVersion, "5.0.1")
    }

    func testADBCandidatePathsCoverHomebrewAndSDKWithoutDuplicates() {
        let paths = ADBClient.candidatePaths(home: "/Users/k", environmentPath: "/opt/homebrew/bin:/usr/bin")
        XCTAssertEqual(paths.first, "/opt/homebrew/bin/adb")
        XCTAssertTrue(paths.contains("/Users/k/Library/Android/sdk/platform-tools/adb"))
        XCTAssertTrue(paths.contains("/usr/bin/adb"))
        XCTAssertEqual(Set(paths).count, paths.count)
    }

    func testADBFailureIsReadable() {
        let e = ADBError.commandFailed(command: "push", status: 1, output: " no devices \n")
        XCTAssertEqual(e.errorDescription, "adb push a échoué (code 1) : no devices")
        XCTAssertNotNil(ADBError.notInstalled.errorDescription)
    }

    func testFreePortIsUsable() {
        XCTAssertGreaterThan(TCPStream.freePort(), 1024)
    }

    func testConnectToClosedPortFails() {
        XCTAssertThrowsError(try TCPStream(port: 1))
    }

    @MainActor
    func testFriendlyNameFromDeviceMeta() {
        XCTAssertEqual(MirrorSession.friendlyName("SM-S921B", fallback: "x"), "Galaxy S24")
    }

    /// Fin à fin sur une vraie socket locale : un faux serveur envoie l'octet factice,
    /// le nom de l'appareil puis un flux vidéo ; on vérifie que tout est relu correctement.
    func testLoopbackStreamParsing() throws {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        var one: Int32 = 1
        setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        _ = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(listener, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        listen(listener, 1)
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(listener, $0, &len) } }
        let port = UInt16(bigEndian: addr.sin_port)

        var payload: [UInt8] = [0]
        var name = Array("SM-S921B".utf8); name += [UInt8](repeating: 0, count: 64 - name.count)
        payload += name
        var w = ByteWriter()
        w.u32(0x6832_3634); w.u32(0x8000_0000); w.u32(1080); w.u32(2340)
        payload += w.bytes
        DispatchQueue.global().async {
            let c = accept(listener, nil, nil)
            _ = payload.withUnsafeBytes { send(c, $0.baseAddress, payload.count, 0) }
            close(c)
            close(listener)
        }
        let s = try TCPStream(port: port)
        XCTAssertEqual(try s.readExactly(1), [0])
        XCTAssertEqual(DeviceMeta.parseName(try s.readExactly(64)), "SM-S921B")
        var d = StreamDemuxer()
        var events: [StreamEvent] = []
        while events.count < 2 { let c = s.read(); if c.isEmpty { break }; events += try d.feed(c) }
        XCTAssertEqual(events, [.codec(.h264), .session(size: IntSize(width: 1080, height: 2340), clientResized: false)])
        XCTAssertThrowsError(try s.readExactly(1))
    }
}
