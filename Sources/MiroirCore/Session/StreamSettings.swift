/// Réglages du flux, regroupés en préréglages compréhensibles.
public struct StreamSettings: Equatable, Codable, Sendable {
    public var videoCodec: VideoCodecChoice
    /// Plus grande dimension envoyée par le téléphone (0 = résolution native).
    public var maxSize: Int
    public var maxFPS: Int
    public var bitRate: Int
    public var audio: Bool
    /// Garder le téléphone éveillé pendant la session.
    public var stayAwake: Bool
    /// Éteindre l'écran du téléphone pendant qu'on joue sur le Mac (économise la batterie).
    public var turnScreenOff: Bool

    public init(videoCodec: VideoCodecChoice = .h264, maxSize: Int = 1920, maxFPS: Int = 60,
                bitRate: Int = 12_000_000, audio: Bool = true, stayAwake: Bool = true, turnScreenOff: Bool = false) {
        self.videoCodec = videoCodec; self.maxSize = maxSize; self.maxFPS = maxFPS
        self.bitRate = bitRate; self.audio = audio; self.stayAwake = stayAwake; self.turnScreenOff = turnScreenOff
    }
}

public enum VideoCodecChoice: String, Codable, CaseIterable, Sendable {
    case h264, h265
    public var label: String { self == .h264 ? "H.264 (latence minimale)" : "H.265 (image plus fine)" }
}

public enum QualityPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case competition, balanced, quality

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .competition: return "Compétition"
        case .balanced: return "Équilibré"
        case .quality: return "Qualité"
        }
    }

    public var subtitle: String {
        switch self {
        case .competition: return "1600 px · 120 i/s · latence minimale"
        case .balanced: return "1920 px · 60 i/s · recommandé"
        case .quality: return "Natif · 60 i/s · H.265"
        }
    }

    public var settings: StreamSettings {
        switch self {
        case .competition: return StreamSettings(videoCodec: .h264, maxSize: 1600, maxFPS: 120, bitRate: 16_000_000)
        case .balanced: return StreamSettings(videoCodec: .h264, maxSize: 1920, maxFPS: 60, bitRate: 12_000_000)
        case .quality: return StreamSettings(videoCodec: .h265, maxSize: 0, maxFPS: 60, bitRate: 24_000_000)
        }
    }
}
