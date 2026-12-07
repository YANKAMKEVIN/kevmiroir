import Darwin
import Foundation

public enum SocketError: LocalizedError, Equatable {
    case connectFailed(Int32), closed, writeFailed(Int32)
    public var errorDescription: String? {
        switch self {
        case let .connectFailed(e): return "Connexion au téléphone impossible (\(String(cString: strerror(e))))."
        case .closed: return "Le téléphone a fermé la connexion."
        case let .writeFailed(e): return "Envoi impossible (\(String(cString: strerror(e))))."
        }
    }
}

/// Socket TCP bloquante vers 127.0.0.1 (le tunnel adb). Bloquante + thread dédié = latence minimale,
/// sans file d'attente intermédiaire.
public final class TCPStream: @unchecked Sendable {
    private let fd: Int32
    private let writeLock = NSLock()
    private var isClosed = false
    private let stateLock = NSLock()

    public init(port: UInt16) throws {
        fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw SocketError.connectFailed(errno) }
        var one: Int32 = 1
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var big: Int32 = 4 << 20
        setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &big, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let r = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        if r != 0 {
            let e = errno
            Darwin.close(fd)
            throw SocketError.connectFailed(e)
        }
    }

    deinit { close() }

    /// Lit jusqu'à `max` octets ; tableau vide = fin de flux.
    public func read(max: Int = 256 * 1024) -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: max)
        let n = buf.withUnsafeMutableBytes { Darwin.recv(fd, $0.baseAddress, max, 0) }
        if n <= 0 { return [] }
        buf.removeSubrange(n...)
        return buf
    }

    /// Lit exactement `count` octets ou lève `closed`.
    public func readExactly(_ count: Int) throws -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(count)
        while out.count < count {
            let chunk = read(max: count - out.count)
            if chunk.isEmpty { throw SocketError.closed }
            out += chunk
        }
        return out
    }

    public func write(_ bytes: [UInt8]) throws {
        writeLock.lock(); defer { writeLock.unlock() }
        var sent = 0
        while sent < bytes.count {
            let n = bytes.withUnsafeBytes { Darwin.send(fd, $0.baseAddress! + sent, bytes.count - sent, 0) }
            if n <= 0 { throw SocketError.writeFailed(errno) }
            sent += n
        }
    }

    public func close() {
        stateLock.lock(); defer { stateLock.unlock() }
        guard !isClosed else { return }
        isClosed = true
        Darwin.shutdown(fd, SHUT_RDWR)
        Darwin.close(fd)
    }

    /// Trouve un port TCP local libre.
    public static func freePort() -> UInt16 {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        defer { Darwin.close(s) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        _ = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(s, $0, &len) } }
        let port = UInt16(bigEndian: addr.sin_port)
        return port == 0 ? 27183 : port
    }
}
