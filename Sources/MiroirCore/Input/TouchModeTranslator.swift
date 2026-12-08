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
    public static func gameKey(_ key: KeyID, down: Bool, modifiers: AndroidMetaState) -> [ControlMessage] {
        guard let code = MacKeyCodes.androidKeycode(for: key) else { return [] }
        return [.injectKeycode(action: down ? .down : .up, keycode: code, metaState: modifiers)]
    }

    public mutating func cancel() -> [ControlMessage] {
        guard dragging, let pos = lastPosition else { dragging = false; return [] }
        dragging = false
        lastPosition = nil
        return [.injectTouch(action: .up, pointerID: PointerID.genericFinger, position: pos, pressure: 0)]
    }
}
