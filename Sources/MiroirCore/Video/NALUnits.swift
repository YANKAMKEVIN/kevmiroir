/// Outils Annex B (H.264 / H.265) : découpe des NAL et conversion au format « longueur + NAL »
/// (AVCC/HVCC) exigé par VideoToolbox.
public enum NALCodec: Sendable { case h264, h265 }

public struct NALUnit: Equatable, Sendable {
    public var bytes: [UInt8]

    public func type(for codec: NALCodec) -> UInt8 {
        guard let first = bytes.first else { return 0xFF }
        switch codec {
        case .h264: return first & 0x1F
        case .h265: return (first >> 1) & 0x3F
        }
    }
}

public enum AnnexB {
    /// Découpe un flux Annex B sur les codes de début 00 00 01 / 00 00 00 01.
    public static func split(_ data: [UInt8]) -> [NALUnit] {
        var units: [NALUnit] = []
        var starts: [(payload: Int, code: Int)] = []
        var i = 0
        let n = data.count
        while i + 2 < n {
            if data[i] == 0, data[i + 1] == 0 {
                if data[i + 2] == 1 {
                    let codeStart = (i > 0 && data[i - 1] == 0) ? i - 1 : i
                    starts.append((i + 3, codeStart))
                    i += 3
                    continue
                }
            }
            i += 1
        }
        for (k, s) in starts.enumerated() {
            var end = k + 1 < starts.count ? starts[k + 1].code : n
            while end > s.payload && data[end - 1] == 0 && k + 1 == starts.count { end -= 1 } // zéros de fin
            if end > s.payload { units.append(NALUnit(bytes: Array(data[s.payload..<end]))) }
        }
        return units
    }

    /// Préfixe chaque NAL de sa longueur sur 4 octets big-endian.
    public static func lengthPrefixed(_ units: [NALUnit]) -> [UInt8] {
        var w = ByteWriter(capacity: units.reduce(0) { $0 + $1.bytes.count + 4 })
        for u in units {
            w.u32(UInt32(u.bytes.count))
            w.raw(u.bytes)
        }
        return w.bytes
    }
}

/// Jeux de paramètres nécessaires pour créer la description de format VideoToolbox.
public struct ParameterSets: Equatable, Sendable {
    public var vps: [UInt8]?
    public var sps: [UInt8]
    public var pps: [UInt8]

    public init(vps: [UInt8]? = nil, sps: [UInt8], pps: [UInt8]) {
        self.vps = vps; self.sps = sps; self.pps = pps
    }

    /// Extrait VPS/SPS/PPS d'un paquet de configuration. nil si incomplet.
    public static func extract(from units: [NALUnit], codec: NALCodec) -> ParameterSets? {
        var vps: [UInt8]?, sps: [UInt8]?, pps: [UInt8]?
        for u in units {
            switch (codec, u.type(for: codec)) {
            case (.h264, 7), (.h265, 33): sps = sps ?? u.bytes
            case (.h264, 8), (.h265, 34): pps = pps ?? u.bytes
            case (.h265, 32): vps = vps ?? u.bytes
            default: break
            }
        }
        guard let s = sps, let p = pps else { return nil }
        if codec == .h265 && vps == nil { return nil }
        return ParameterSets(vps: vps, sps: s, pps: p)
    }

    /// Unités ordonnées comme VideoToolbox les attend.
    public var ordered: [[UInt8]] { (vps.map { [$0] } ?? []) + [sps, pps] }
}

/// Assemble config + trames et indique quand reconstruire le décodeur.
public struct VideoPacketAssembler: Sendable {
    public struct Output: Equatable, Sendable {
        /// Non nil quand de nouveaux paramètres arrivent (début, rotation) : recréer le format.
        public var newParameterSets: ParameterSets?
        public var sample: [UInt8]
        public var isKeyFrame: Bool
        public var ptsMicroseconds: UInt64
    }

    public let codec: NALCodec
    public private(set) var current: ParameterSets?
    private var pendingConfig: ParameterSets?

    public init(codec: NALCodec) { self.codec = codec }

    /// Paquet de configuration reçu : on le garde pour la prochaine trame.
    public mutating func config(_ data: [UInt8]) {
        if let ps = ParameterSets.extract(from: AnnexB.split(data), codec: codec) { pendingConfig = ps }
    }

    /// Trame reçue : rend l'échantillon prêt pour VideoToolbox, ou nil s'il est inutilisable
    /// (aucun paramètre connu encore → on attend la prochaine image clé).
    public mutating func frame(_ packet: StreamPacket) -> Output? {
        let units = AnnexB.split(packet.data)
        // Certains encodeurs répètent SPS/PPS dans l'image clé elle-même.
        if let inline = ParameterSets.extract(from: units, codec: codec) { pendingConfig = inline }
        var changed: ParameterSets?
        if let p = pendingConfig, p != current {
            current = p
            changed = p
        }
        pendingConfig = nil
        guard current != nil else { return nil }
        let media = units.filter { !Self.isParameterSet($0.type(for: codec), codec: codec) }
        guard !media.isEmpty else { return nil }
        return Output(newParameterSets: changed,
                      sample: AnnexB.lengthPrefixed(media),
                      isKeyFrame: packet.isKeyFrame,
                      ptsMicroseconds: packet.ptsMicroseconds)
    }

    static func isParameterSet(_ type: UInt8, codec: NALCodec) -> Bool {
        switch codec {
        case .h264: return type == 7 || type == 8
        case .h265: return type == 32 || type == 33 || type == 34
        }
    }
}
