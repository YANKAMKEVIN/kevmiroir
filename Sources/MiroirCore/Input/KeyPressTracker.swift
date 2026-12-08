/// Retient les touches Android actuellement enfoncées côté téléphone, pour pouvoir toutes
/// les relâcher d'un coup (fenêtre qui perd le focus, changement de mode, fin de partie).
/// Sans ça, une touche tenue au moment d'un ⌘Tab reste « enfoncée » dans le jeu.
public struct KeyPressTracker: Sendable, Equatable {
    private var held: [AndroidKeycode] = []

    public init() {}

    public var heldKeycodes: [AndroidKeycode] { held }
    public var isEmpty: Bool { held.isEmpty }

    /// À appeler avec chaque lot de messages réellement envoyés.
    public mutating func observe(_ messages: [ControlMessage]) {
        for message in messages {
            guard case let .injectKeycode(action, keycode, _, _) = message else { continue }
            switch action {
            case .down: if !held.contains(keycode) { held.append(keycode) }
            case .up: held.removeAll { $0 == keycode }
            }
        }
    }

    /// Messages de relâchement pour tout ce qui est encore enfoncé (dans l'ordre inverse d'appui).
    public mutating func releaseAll() -> [ControlMessage] {
        defer { held = [] }
        return held.reversed().map { .injectKeycode(action: .up, keycode: $0) }
    }
}
