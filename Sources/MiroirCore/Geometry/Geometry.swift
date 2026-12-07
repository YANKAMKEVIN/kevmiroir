/// Types géométriques indépendants de CoreGraphics (le cœur compile sous Linux).
public struct IntSize: Hashable, Codable, Sendable, CustomStringConvertible {
    public var width: Int
    public var height: Int
    public init(width: Int, height: Int) { self.width = width; self.height = height }
    public var isLandscape: Bool { width > height }
    public var description: String { "\(width)×\(height)" }
}

public struct IntPoint: Hashable, Codable, Sendable {
    public var x: Int
    public var y: Int
    public init(x: Int, y: Int) { self.x = x; self.y = y }
}

public struct Vec2: Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
    public static let zero = Vec2(x: 0, y: 0)
    public static func + (a: Vec2, b: Vec2) -> Vec2 { Vec2(x: a.x + b.x, y: a.y + b.y) }
    public static func - (a: Vec2, b: Vec2) -> Vec2 { Vec2(x: a.x - b.x, y: a.y - b.y) }
    public static func * (a: Vec2, k: Double) -> Vec2 { Vec2(x: a.x * k, y: a.y * k) }
    public var length: Double { (x * x + y * y).squareRoot() }
    public var normalized: Vec2 { let l = length; return l == 0 ? .zero : Vec2(x: x / l, y: y / l) }
}

public struct Rect: Hashable, Sendable {
    public var origin: Vec2
    public var width: Double
    public var height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        origin = Vec2(x: x, y: y); self.width = width; self.height = height
    }
    public func contains(_ p: Vec2) -> Bool {
        p.x >= origin.x && p.y >= origin.y && p.x < origin.x + width && p.y < origin.y + height
    }
}

/// Position relative dans l'écran du téléphone : (0,0) en haut à gauche, (1,1) en bas à droite.
/// Les profils de touches l'utilisent pour rester valables quelle que soit la résolution envoyée.
public struct NormalizedPoint: Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }

    public var clamped: NormalizedPoint { NormalizedPoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1)) }

    public func toDevice(_ frame: IntSize) -> IntPoint {
        let c = clamped
        return IntPoint(x: Int((c.x * Double(frame.width - 1)).rounded()),
                        y: Int((c.y * Double(frame.height - 1)).rounded()))
    }

    public func offset(by v: Vec2) -> NormalizedPoint { NormalizedPoint(x: x + v.x, y: y + v.y) }
}

/// Calcule où la vidéo s'affiche dans la fenêtre (letterbox, ratio conservé)
/// et convertit les coordonnées fenêtre ↔ téléphone.
public struct Letterbox: Equatable, Sendable {
    public let frame: IntSize
    public let viewWidth: Double
    public let viewHeight: Double
    public let content: Rect

    public init(frame: IntSize, viewWidth: Double, viewHeight: Double) {
        self.frame = frame
        self.viewWidth = viewWidth
        self.viewHeight = viewHeight
        guard frame.width > 0, frame.height > 0, viewWidth > 0, viewHeight > 0 else {
            content = Rect(x: 0, y: 0, width: 0, height: 0)
            return
        }
        let scale = min(viewWidth / Double(frame.width), viewHeight / Double(frame.height))
        let w = Double(frame.width) * scale
        let h = Double(frame.height) * scale
        content = Rect(x: (viewWidth - w) / 2, y: (viewHeight - h) / 2, width: w, height: h)
    }

    /// Point fenêtre (origine en haut à gauche) → coordonnées normalisées, nil hors de l'image.
    public func normalized(fromView p: Vec2) -> NormalizedPoint? {
        guard content.width > 0, content.contains(p) else { return nil }
        return NormalizedPoint(x: (p.x - content.origin.x) / content.width,
                               y: (p.y - content.origin.y) / content.height)
    }

    /// Comme `normalized(fromView:)` mais borne au bord de l'image (utile pendant un glisser).
    public func normalizedClamped(fromView p: Vec2) -> NormalizedPoint {
        guard content.width > 0 else { return NormalizedPoint(x: 0, y: 0) }
        return NormalizedPoint(x: (p.x - content.origin.x) / content.width,
                               y: (p.y - content.origin.y) / content.height).clamped
    }

    public func devicePosition(fromView p: Vec2) -> DevicePosition? {
        normalized(fromView: p).map { DevicePosition(point: $0.toDevice(frame), frameSize: frame) }
    }

    public func viewPoint(for n: NormalizedPoint) -> Vec2 {
        Vec2(x: content.origin.x + n.x * content.width, y: content.origin.y + n.y * content.height)
    }
}
