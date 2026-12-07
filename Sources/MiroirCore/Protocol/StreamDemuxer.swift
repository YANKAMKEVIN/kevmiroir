/// Codecs annoncés par scrcpy-server (identifiant 32 bits = ASCII big-endian).
public enum StreamCodec: Equatable, Sendable {
    case h264, h265, av1, opus, aac, flac, raw
    case unknown(UInt32)

    public init(id: UInt32) {
        switch id {
        case 0x6832_3634: self = .h264
        case 0x6832_3635: self = .h265
        case 0x0061_7631: self = .av1
        case 0x6F70_7573: self = .opus
        case 0x0061_6163: self = .aac
        case 0x666C_6143: self = .flac
        case 0x0072_6177: self = .raw
        default: self = .unknown(id)
        }
    }

    /// Nom à passer en option au serveur (`video_codec=` / `audio_codec=`).
    public var serverName: String? {
        switch self {
        case .h264: return "h264"
        case .h265: return "h265"
        case .av1: return "av1"
        case .opus: return "opus"
        case .aac: return "aac"
        case .flac: return "flac"
        case .raw: return "raw"
        case .unknown: return nil
        }
    }
}

/// Événements extraits d'un flux vidéo/audio scrcpy.
public enum StreamEvent: Equatable, Sendable {
    /// Le téléphone a désactivé ce flux (ex. : capture audio impossible). Non bloquant.
    case disabled
    /// Erreur de configuration côté téléphone : la session doit s'arrêter.
    case configurationError
    case codec(StreamCodec)
    /// Nouvelle session vidéo (démarrage, rotation, redimensionnement).
    case session(size: IntSize, clientResized: Bool)
    /// Paquet de configuration (SPS/PPS pour H.264) — à fusionner avec la trame suivante.
    case config([UInt8])
    case frame(StreamPacket)
}

public struct StreamPacket: Equatable, Sendable {
    public var ptsMicroseconds: UInt64
    public var isKeyFrame: Bool
    public var data: [UInt8]
}

/// Démultiplexeur incrémental du protocole de flux scrcpy-server v5 :
///
///     [codec id : 4 octets]
///     répété : [en-tête 12 octets][charge utile]
///
/// En-tête : bit 63 = méta de session (flags:u32, largeur:u32, hauteur:u32),
/// sinon pts:u64 (bit 62 = config, bit 61 = image clé) + taille:u32.
public struct StreamDemuxer: Sendable {
    public enum DemuxError: Error, Equatable { case emptyPacket, packetTooLarge(UInt32), invalidSessionSize }

    static let flagSession: UInt64 = 1 << 63
    static let flagConfig: UInt64 = 1 << 62
    static let flagKeyFrame: UInt64 = 1 << 61
    static let ptsMask: UInt64 = flagKeyFrame - 1
    /// Garde-fou : une image H.264 4K très détaillée tient largement dessous.
    public static let maxPacketSize: UInt32 = 16 << 20

    private enum State { case awaitingCodec, awaitingHeader, finished }
    private var state: State = .awaitingCodec
    private var buffer: [UInt8] = []
    private var readOffset = 0

    public init() {}

    public mutating func feed(_ bytes: [UInt8]) throws -> [StreamEvent] {
        buffer.append(contentsOf: bytes)
        var events: [StreamEvent] = []
        loop: while true {
            switch state {
            case .finished:
                break loop
            case .awaitingCodec:
                var r = ByteReader(buffer, offset: readOffset)
                guard let id = r.u32() else { break loop }
                readOffset = r.offset
                switch id {
                case 0: events.append(.disabled); state = .finished
                case 1: events.append(.configurationError); state = .finished
                default: events.append(.codec(StreamCodec(id: id))); state = .awaitingHeader
                }
            case .awaitingHeader:
                var r = ByteReader(buffer, offset: readOffset)
                guard let head = r.u64(), let tail = r.u32() else { break loop }
                if head & Self.flagSession != 0 {
                    let flags = UInt32(truncatingIfNeeded: head >> 32)
                    let width = Int(UInt32(truncatingIfNeeded: head))
                    let height = Int(tail)
                    guard width > 0, height > 0 else { throw DemuxError.invalidSessionSize }
                    events.append(.session(size: IntSize(width: width, height: height), clientResized: flags & 1 != 0))
                    readOffset = r.offset
                    continue
                }
                guard tail > 0 else { throw DemuxError.emptyPacket }
                guard tail <= Self.maxPacketSize else { throw DemuxError.packetTooLarge(tail) }
                guard let payload = r.take(Int(tail)) else { break loop }
                readOffset = r.offset
                if head & Self.flagConfig != 0 {
                    events.append(.config(payload))
                } else {
                    events.append(.frame(StreamPacket(ptsMicroseconds: head & Self.ptsMask,
                                                      isKeyFrame: head & Self.flagKeyFrame != 0,
                                                      data: payload)))
                }
            }
        }
        compact()
        return events
    }

    /// Évite que le tampon grossisse indéfiniment sans recopier à chaque paquet.
    private mutating func compact() {
        if readOffset > 0 && (readOffset >= buffer.count || readOffset > 1 << 20) {
            buffer.removeFirst(readOffset)
            readOffset = 0
        }
    }
}

/// Lit la méta de l'appareil (64 octets, nom UTF-8 terminé par des zéros).
public enum DeviceMeta {
    public static let length = 64

    public static func parseName(_ bytes: [UInt8]) -> String {
        let trimmed = bytes.prefix(length).prefix { $0 != 0 }
        return String(decoding: trimmed, as: UTF8.self)
    }
}
