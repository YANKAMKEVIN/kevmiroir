/// Mode « tactile » : la souris se comporte comme un doigt et le clavier comme un clavier Android.
/// Pur : reçoit des positions dans la vue et rend les messages à envoyer.
public struct TouchModeTranslator: Sendable {
    public enum Button: Sendable { case primary, secondary, middle }

    public var letterbox: Letterbox
    private var dragging = false
    private var lastPosition: DevicePosition?

    public init(letterbox: Letterbox) { self.letterbox = letterbox }

    public mutating func mouseDown(_ button: Button, at p: Vec2) -> [ControlMessage] {
        switch button {
        case .primary:
            guard let pos = letterbox.devicePosition(fromView: p) else { return [] }
            dragging = true
            lastPosition = pos
            return [.injectTouch(action: .down, pointerID: PointerID.genericFinger, position: pos, pressure: 1)]
        case .secondary:
            // Clic droit = Retour (et rallume l'écran s'il est éteint), comme sur la plupart des outils.
            return [.backOrScreenOn(action: .down)]
        case .middle:
            return [.injectKeycode(action: .down, keycode: .home)]
        }
    }

    public mutating func mouseDragged(to p: Vec2) -> [ControlMessage] {
        guard dragging else { return [] }
        let n = letterbox.normalizedClamped(fromView: p)
        let pos = DevicePosition(point: n.toDevice(letterbox.frame), frameSize: letterbox.frame)
        guard pos != lastPosition else { return [] }
        lastPosition = pos
        return [.injectTouch(action: .move, pointerID: PointerID.genericFinger, position: pos, pressure: 1)]
    }

    public mutating func mouseUp(_ button: Button, at p: Vec2) -> [ControlMessage] {
        switch button {
        case .primary:
            guard dragging else { return [] }
            dragging = false
            let n = letterbox.normalizedClamped(fromView: p)
            let pos = DevicePosition(point: n.toDevice(letterbox.frame), frameSize: letterbox.frame)
            lastPosition = nil
            return [.injectTouch(action: .up, pointerID: PointerID.genericFinger, position: pos, pressure: 0)]
        case .secondary:
            return [.backOrScreenOn(action: .up)]
        case .middle:
            return [.injectKeycode(action: .up, keycode: .home)]
        }
    }

    /// Molette / trackpad : `dx`, `dy` en « crans » (positif = vers le haut / la gauche du contenu).
    public func scroll(at p: Vec2, dx: Double, dy: Double) -> [ControlMessage] {
        guard let pos = letterbox.devicePosition(fromView: p), dx != 0 || dy != 0 else { return [] }
        return [.injectScroll(position: pos, horizontal: dx, vertical: dy)]
    }

    /// Touche clavier. Les caractères imprimables passent par `text` (respecte AZERTY, accents) ;
    /// les touches spéciales et raccourcis passent par des codes Android.
    public static func key(_ key: KeyID, down: Bool, text: String?, modifiers: AndroidMetaState) -> [ControlMessage] {
        let hasCommandModifiers = modifiers.contains(.ctrlOn) || modifiers.contains(.altOn) || modifiers.contains(.metaOn)
        if down, !hasCommandModifiers, let text, !text.isEmpty, text.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7F }) {
            return [.injectText(text)]
        }
        if !hasCommandModifiers, let text, !text.isEmpty, text.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7F }) {
            return [] // le relâchement d'une touche tapée en texte n'envoie rien
        }
        guard let code = MacKeyCodes.androidKeycode(for: key) else { return [] }
        return [.injectKeycode(action: down ? .down : .up, keycode: code, metaState: modifiers)]
    }

    /// Mode « clavier du jeu » : chaque touche part comme une vraie touche Android (appui + relâchement),
    /// sans passer par la saisie de texte — c'est ce qu'attendent les jeux qui gèrent le clavier.
    ///
    /// `layoutCharacter` est le caractère que la touche produit sur le clavier de l'utilisateur :
    /// une lettre ou un chiffre part selon ce qui est gravé (AZERTY : la touche « M » envoie M),
    /// sauf les touches de déplacement WASD, gardées à leur place physique (ZQSD en AZERTY).
    public static func gameKey(_ key: KeyID, down: Bool, modifiers: AndroidMetaState,
                               layoutCharacter: String? = nil) -> [ControlMessage] {
        guard let code = gameKeycode(for: key, layoutCharacter: layoutCharacter) else { return [] }
        return [.injectKeycode(action: down ? .down : .up, keycode: code, metaState: modifiers)]
    }

    /// Touches gardées à leur position physique, quelle que soit la disposition (déplacements).
    public static let positionalGameKeys: Set<KeyID> = [KeyID("KeyW"), KeyID("KeyA"), KeyID("KeyS"), KeyID("KeyD")]

    private static let punctuation: [Character: AndroidKeycode] = [
        ",": .comma, ".": .period, ";": .semicolon, "/": .slash, "'": .apostrophe, "-": .minus,
        "=": .equals, "[": .leftBracket, "]": .rightBracket, "\\": .backslash, "`": .grave,
    ]

    public static func gameKeycode(for key: KeyID, layoutCharacter: String?) -> AndroidKeycode? {
        if key.isLayoutDependent, !positionalGameKeys.contains(key),
           let c = layoutCharacter?.trimmingCharacters(in: .whitespacesAndNewlines), c.count == 1, let ch = c.first {
            if let letter = AndroidKeycode.letter(ch), ch.isASCII { return letter }
            if let d = ch.wholeNumberValue, ch.isASCII, let digit = AndroidKeycode.digit(d) { return digit }
            if let sign = punctuation[ch] { return sign }
        }
        return MacKeyCodes.androidKeycode(for: key)
    }

    public mutating func cancel() -> [ControlMessage] {
        guard dragging, let pos = lastPosition else { dragging = false; return [] }
        dragging = false
        lastPosition = nil
        return [.injectTouch(action: .up, pointerID: PointerID.genericFinger, position: pos, pressure: 0)]
    }
}
