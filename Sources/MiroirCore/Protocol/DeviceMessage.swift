/// Messages envoyés par le téléphone sur la socket de contrôle.
public enum DeviceMessage: Equatable, Sendable {
    case clipboard(String)
    case ackClipboard(sequence: UInt64)
    case uhidOutput(id: UInt16, data: [UInt8])
}

/// Décodeur incrémental : on lui donne des octets au fil de l'eau, il rend les messages complets.
public struct DeviceMessageParser: Sendable {
    public enum ParseError: Error, Equatable { case unknownType(UInt8), tooLarge(Int) }

    private var buffer: [UInt8] = []
    public static let maxMessageSize = 1 << 18

    public init() {}

    public mutating func feed(_ bytes: [UInt8]) throws -> [DeviceMessage] {
        buffer.append(contentsOf: bytes)
        var out: [DeviceMessage] = []
        while let (msg, consumed) = try parseOne() {
            out.append(msg)
            buffer.removeFirst(consumed)
        }
        return out
    }

    private func parseOne() throws -> (DeviceMessage, Int)? {
        var r = ByteReader(buffer)
        guard let type = r.u8() else { return nil }
        switch type {
        case 0:
            guard let len = r.u32() else { return nil }
            guard Int(len) <= Self.maxMessageSize else { throw ParseError.tooLarge(Int(len)) }
            guard let raw = r.take(Int(len)) else { return nil }
            return (.clipboard(String(decoding: raw, as: UTF8.self)), r.offset)
        case 1:
            guard let seq = r.u64() else { return nil }
            return (.ackClipboard(sequence: seq), r.offset)
        case 2:
            guard let id = r.u16(), let len = r.u16(), let data = r.take(Int(len)) else { return nil }
            return (.uhidOutput(id: id, data: data), r.offset)
        default:
            throw ParseError.unknownType(type)
        }
    }
}
