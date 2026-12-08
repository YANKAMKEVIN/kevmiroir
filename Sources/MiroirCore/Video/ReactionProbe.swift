/// Mesure le temps de réaction de bout en bout (touche envoyée → image modifiée reçue) sans décoder
/// la vidéo : quand l'écran change beaucoup (menu qui s'ouvre), l'encodeur produit une image bien plus
/// lourde que les précédentes. On repère ce pic par rapport à la médiane récente.
public struct ReactionProbe: Sendable {
    public var factor: Double
    public var minimumBytes: Int
    private var recent: [Int] = []
    private let window: Int
    private var armedAt: Double?

    public init(factor: Double = 2.5, minimumBytes: Int = 8_000, window: Int = 30) {
        self.factor = factor; self.minimumBytes = minimumBytes; self.window = window
    }

    public var baseline: Int {
        guard !recent.isEmpty else { return 0 }
        let sorted = recent.sorted()
        return sorted[sorted.count / 2]
    }

    /// À appeler au moment où la touche part.
    public mutating func arm(at time: Double) { armedAt = time }

    public var isArmed: Bool { armedAt != nil }

    /// Une image reçue. Rend le délai (s) si c'est la réaction attendue.
    public mutating func frame(bytes: Int, at time: Double) -> Double? {
        defer {
            recent.append(bytes)
            if recent.count > window { recent.removeFirst() }
        }
        guard let start = armedAt, time >= start, recent.count >= 5 else { return nil }
        let threshold = max(Double(minimumBytes), Double(baseline) * factor)
        if Double(bytes) >= threshold {
            armedAt = nil
            return time - start
        }
        return nil
    }

    /// Statistiques d'une série de mesures (secondes) : médiane et 90e centile.
    public static func summary(_ samples: [Double]) -> (median: Double, p90: Double)? {
        guard !samples.isEmpty else { return nil }
        let s = samples.sorted()
        let p90 = s[min(s.count - 1, Int((Double(s.count) * 0.9).rounded(.up)) - 1)]
        return (s[s.count / 2], p90)
    }
}
