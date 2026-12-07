/// Entrées du Mac reçues par le moteur de mapping.
public enum MappingInput: Equatable, Sendable {
    case keyDown(KeyID)
    case keyUp(KeyID)
    /// Déplacement relatif de la souris, en points écran.
    case mouseDelta(Vec2)
}

/// Traduit clavier/souris en touchers multipoints selon un `GameProfile`.
/// Pur et déterministe : aucune horloge système, le temps est passé en paramètre → testable.
public struct KeymapEngine: Sendable {
    public private(set) var profile: GameProfile
    public private(set) var frame: IntSize
    public private(set) var isAiming = false

    /// Distance max (normalisée) du doigt de visée avant qu'on le relève pour le recentrer.
    public var aimLeash: Double = 0.18
    /// Conversion points souris → unités normalisées, multipliée par la sensibilité du profil.
    public var aimPointsToNormalized: Double = 1.0 / 1400

    private var pressedKeys: Set<KeyID> = []
    private var activeTaps: [KeyID: (pointer: UInt64, at: NormalizedPoint)] = [:]
    private var joystickTouch: [Int: NormalizedPoint] = [:]       // index de commande → position du doigt
    private var aimFinger: NormalizedPoint?
    private var swipes: [UInt64: SwipeAnimation] = [:]

    struct SwipeAnimation: Sendable {
        var from: NormalizedPoint
        var to: NormalizedPoint
        var start: Double
        var duration: Double
    }

    public init(profile: GameProfile, frame: IntSize) {
        self.profile = profile
        self.frame = frame
    }

    /// Le moteur capture-t-il cette touche ? (sinon l'appli peut la traiter autrement)
    public func handles(_ key: KeyID) -> Bool {
        if key == profile.aimToggleKey { return true }
        return profile.controls.contains { $0.kind.keys.contains(key) }
    }

    public var hasActiveTouches: Bool {
        !activeTaps.isEmpty || !joystickTouch.isEmpty || aimFinger != nil || !swipes.isEmpty
    }

    public static func pointer(forControlAt index: Int) -> UInt64 { PointerID.mappingBase + UInt64(index) }
    static let aimPointer: UInt64 = PointerID.mappingBase + 0x800

    // MARK: - Entrées

    public mutating func handle(_ input: MappingInput, now: Double) -> [ControlMessage] {
        switch input {
        case let .keyDown(key):
            guard pressedKeys.insert(key).inserted else { return [] } // répétition auto ignorée
            return keyChanged(key, down: true, now: now)
        case let .keyUp(key):
            guard pressedKeys.remove(key) != nil else { return [] }
            return keyChanged(key, down: false, now: now)
        case let .mouseDelta(d):
            return aimMoved(by: d)
        }
    }

    /// Fait avancer les glissements en cours. À appeler à chaque image (~120 Hz).
    public mutating func tick(now: Double) -> [ControlMessage] {
        var out: [ControlMessage] = []
        for (pointer, anim) in swipes.sorted(by: { $0.key < $1.key }) {
            let t = anim.duration <= 0 ? 1 : min(max((now - anim.start) / anim.duration, 0), 1)
            let p = NormalizedPoint(x: anim.from.x + (anim.to.x - anim.from.x) * t,
                                    y: anim.from.y + (anim.to.y - anim.from.y) * t)
            out.append(touch(.move, pointer, p))
            if t >= 1 {
                out.append(touch(.up, pointer, p))
                swipes[pointer] = nil
            }
        }
        return out
    }

    /// Relâche tout (perte de focus, changement de profil) pour ne jamais laisser un doigt « collé ».
    public mutating func releaseAll() -> [ControlMessage] {
        var out: [ControlMessage] = []
        for (_, t) in activeTaps.sorted(by: { $0.value.pointer < $1.value.pointer }) { out.append(touch(.up, t.pointer, t.at)) }
        for (i, p) in joystickTouch.sorted(by: { $0.key < $1.key }) { out.append(touch(.up, Self.pointer(forControlAt: i), p)) }
        if let a = aimFinger { out.append(touch(.up, Self.aimPointer, a)) }
        for (pointer, anim) in swipes.sorted(by: { $0.key < $1.key }) { out.append(touch(.up, pointer, anim.to)) }
        activeTaps = [:]; joystickTouch = [:]; aimFinger = nil; swipes = [:]; pressedKeys = []; isAiming = false
        return out
    }

    /// Nouvelle taille vidéo (rotation) : on relâche tout, les anciennes coordonnées ne valent plus.
    public mutating func updateFrame(_ newFrame: IntSize) -> [ControlMessage] {
        guard newFrame != frame else { return [] }
        let released = releaseAll()
        frame = newFrame
        return released
    }

    public mutating func setProfile(_ p: GameProfile) -> [ControlMessage] {
        let released = releaseAll()
        profile = p
        return released
    }

    // MARK: - Logique

    private mutating func keyChanged(_ key: KeyID, down: Bool, now: Double) -> [ControlMessage] {
        var out: [ControlMessage] = []
        if down, key == profile.aimToggleKey, profile.aimControl != nil {
            isAiming.toggle()
            if !isAiming, let a = aimFinger { out.append(touch(.up, Self.aimPointer, a)); aimFinger = nil }
            return out
        }
        for (index, control) in profile.controls.enumerated() where control.kind.keys.contains(key) {
            let pointer = Self.pointer(forControlAt: index)
            switch control.kind {
            case let .tap(_, at):
                if down {
                    activeTaps[key] = (pointer, at)
                    out.append(touch(.down, pointer, at))
                } else if let t = activeTaps.removeValue(forKey: key) {
                    out.append(touch(.up, t.pointer, t.at))
                }
            case let .joystick(up, dn, left, right, center, radius):
                var v = Vec2.zero
                if pressedKeys.contains(up) { v.y -= 1 }
                if pressedKeys.contains(dn) { v.y += 1 }
                if pressedKeys.contains(left) { v.x -= 1 }
                if pressedKeys.contains(right) { v.x += 1 }
                let dir = v.normalized
                // Rayon exprimé en fraction de la hauteur ; on corrige l'axe X selon le ratio d'écran.
                let aspect = frame.width > 0 ? Double(frame.height) / Double(frame.width) : 1
                let target = center.offset(by: Vec2(x: dir.x * radius * aspect, y: dir.y * radius))
                if dir == .zero {
                    if let p = joystickTouch.removeValue(forKey: index) { out.append(touch(.up, pointer, p)) }
                } else if joystickTouch[index] == nil {
                    out.append(touch(.down, pointer, center))
                    out.append(touch(.move, pointer, target))
                    joystickTouch[index] = target
                } else {
                    out.append(touch(.move, pointer, target))
                    joystickTouch[index] = target
                }
            case let .swipe(_, from, to, durationMs):
                guard down, swipes[pointer] == nil else { break }
                swipes[pointer] = SwipeAnimation(from: from, to: to, start: now, duration: Double(durationMs) / 1000)
                out.append(touch(.down, pointer, from))
            case .aim:
                break
            }
        }
        return out
    }

    private mutating func aimMoved(by delta: Vec2) -> [ControlMessage] {
        guard isAiming, let control = profile.aimControl, case let .aim(center, sensitivity) = control.kind else { return [] }
        let aspect = frame.width > 0 ? Double(frame.height) / Double(frame.width) : 1
        let step = Vec2(x: delta.x * aimPointsToNormalized * sensitivity * aspect,
                        y: delta.y * aimPointsToNormalized * sensitivity)
        var out: [ControlMessage] = []
        var finger: NormalizedPoint
        if let f = aimFinger {
            finger = f
        } else {
            finger = center
            out.append(touch(.down, Self.aimPointer, center))
        }
        var next = finger.offset(by: step)
        let dist = Vec2(x: next.x - center.x, y: next.y - center.y).length
        if dist > aimLeash || next.clamped != next {
            // Le doigt arrive au bord : on le relève et on le repose au centre, comme un joueur.
            out.append(touch(.up, Self.aimPointer, finger))
            out.append(touch(.down, Self.aimPointer, center))
            next = center.offset(by: step)
        }
        out.append(touch(.move, Self.aimPointer, next))
        aimFinger = next
        return out
    }

    private func touch(_ action: MotionAction, _ pointer: UInt64, _ p: NormalizedPoint) -> ControlMessage {
        .injectTouch(action: action, pointerID: pointer,
                     position: DevicePosition(point: p.toDevice(frame), frameSize: frame),
                     pressure: action == .up ? 0 : 1)
    }
}
