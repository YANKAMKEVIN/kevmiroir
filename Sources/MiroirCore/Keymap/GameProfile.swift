import Foundation

/// Une commande de jeu : ce qu'une ou plusieurs touches du Mac font sur l'écran tactile.
public enum ControlKind: Equatable, Codable, Sendable {
    /// Appui tenu tant que la touche est enfoncée (tir, saut, compétence…).
    case tap(key: KeyID, at: NormalizedPoint)
    /// Joystick virtuel piloté par 4 touches (ZQSD/WASD, flèches).
    case joystick(up: KeyID, down: KeyID, left: KeyID, right: KeyID, center: NormalizedPoint, radius: Double)
    /// Glissement automatique (esquive, roulade…) déclenché par une touche.
    case swipe(key: KeyID, from: NormalizedPoint, to: NormalizedPoint, durationMs: Int)
    /// Caméra à la souris (FPS/TPS) : la souris déplace un doigt virtuel dans la zone.
    case aim(center: NormalizedPoint, sensitivity: Double)

    /// Touches que cette commande capture.
    public var keys: [KeyID] {
        switch self {
        case let .tap(key, _), let .swipe(key, _, _, _): return [key]
        case let .joystick(up, down, left, right, _, _): return [up, down, left, right]
        case .aim: return []
        }
    }

    /// Position principale (pour l'éditeur et l'affichage).
    public var anchor: NormalizedPoint {
        switch self {
        case let .tap(_, at): return at
        case let .joystick(_, _, _, _, center, _): return center
        case let .swipe(_, from, _, _): return from
        case let .aim(center, _): return center
        }
    }

    public var displayName: String {
        switch self {
        case .tap: return "Touche"
        case .joystick: return "Joystick"
        case .swipe: return "Glissement"
        case .aim: return "Visée souris"
        }
    }
}

public struct GameControl: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var kind: ControlKind
    public var label: String?

    public init(id: UUID = UUID(), kind: ControlKind, label: String? = nil) {
        self.id = id; self.kind = kind; self.label = label
    }
}

/// Profil de touches pour un jeu.
public struct GameProfile: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var name: String
    /// Paquet Android du jeu (ex. `com.supercell.brawlstars`) pour l'activer automatiquement.
    public var packageName: String?
    public var controls: [GameControl]
    /// Touche qui active/désactive la visée souris (le curseur est alors capturé).
    public var aimToggleKey: KeyID?
    /// Le jeu gère lui-même le clavier (ex. jeux Godot/Unity) : les touches non placées sur l'écran
    /// lui sont transmises telles quelles, comme un vrai clavier branché au téléphone.
    public var sendKeysToGame: Bool

    public init(id: UUID = UUID(), name: String, packageName: String? = nil,
                controls: [GameControl] = [], aimToggleKey: KeyID? = nil, sendKeysToGame: Bool = false) {
        self.id = id; self.name = name; self.packageName = packageName
        self.controls = controls; self.aimToggleKey = aimToggleKey; self.sendKeysToGame = sendKeysToGame
    }

    private enum CodingKeys: String, CodingKey { case id, name, packageName, controls, aimToggleKey, sendKeysToGame }

    /// Décodage tolérant : un champ ajouté dans une version récente prend sa valeur par défaut
    /// quand on relit une sauvegarde plus ancienne.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        packageName = try c.decodeIfPresent(String.self, forKey: .packageName)
        controls = try c.decodeIfPresent([GameControl].self, forKey: .controls) ?? []
        aimToggleKey = try c.decodeIfPresent(KeyID.self, forKey: .aimToggleKey)
        sendKeysToGame = try c.decodeIfPresent(Bool.self, forKey: .sendKeysToGame) ?? false
    }

    /// Le mode jeu a-t-il quelque chose à faire avec ce profil ?
    public var isPlayable: Bool { !controls.isEmpty || sendKeysToGame }

    /// Conflits : une même touche utilisée par deux commandes.
    public var conflictingKeys: Set<KeyID> {
        var seen: Set<KeyID> = []
        var dup: Set<KeyID> = []
        var all = controls.flatMap { $0.kind.keys }
        if let t = aimToggleKey { all.append(t) }
        for k in all where !seen.insert(k).inserted { dup.insert(k) }
        return dup
    }

    public var aimControl: GameControl? {
        controls.first { if case .aim = $0.kind { return true } else { return false } }
    }
}

public extension GameProfile {
    /// Pokemake (jeu Godot de Kevin) : il comprend déjà le clavier (ZQSD/flèches, E/Espace, Maj, Échap/M, B).
    /// On transmet donc les vraies touches ; la souris reste un doigt pour les menus et les combats.
    static let pokemakeID = UUID(uuidString: "5A1E0000-0000-4000-8000-00000000CAFE")!
    static var pokemake: GameProfile {
        GameProfile(id: pokemakeID, name: "Pokemake", packageName: "dev.kevin.kanto2026", sendKeysToGame: true)
    }

    /// Dragon Ball Legends (portrait) : positions relevées sur un S24 (886×1920) en combat.
    /// Cartes 1-4, glissements gauche/droite pour l'esquive, Espace pour attaquer ;
    /// la souris reste un doigt pour tout le reste.
    static let dragonBallLegendsID = UUID(uuidString: "D8B1E000-0000-4000-8000-0000000DB1E0")!
    static var dragonBallLegends: GameProfile {
        func at(_ x: Double, _ y: Double) -> NormalizedPoint { NormalizedPoint(x: x, y: y) }
        let field = at(0.5, 0.42) // zone libre du combat, entre la barre de vie et les cartes
        return GameProfile(
            id: dragonBallLegendsID, name: "Dragon Ball Legends", packageName: "com.bandainamcoent.dblegends_ww",
            controls: [
                GameControl(kind: .tap(key: KeyID("Digit1"), at: at(0.378, 0.735)), label: "Carte 1"),
                GameControl(kind: .tap(key: KeyID("Digit2"), at: at(0.542, 0.722)), label: "Carte 2"),
                GameControl(kind: .tap(key: KeyID("Digit3"), at: at(0.711, 0.707)), label: "Carte 3"),
                GameControl(kind: .tap(key: KeyID("Digit4"), at: at(0.880, 0.692)), label: "Carte 4"),
                GameControl(kind: .tap(key: .space, at: field), label: "Attaque"),
                GameControl(kind: .swipe(key: KeyID("KeyA"), from: at(0.38, 0.42), to: at(0.10, 0.42), durationMs: 90), label: "Esquive ←"),
                GameControl(kind: .swipe(key: KeyID("KeyD"), from: at(0.62, 0.42), to: at(0.90, 0.42), durationMs: 90), label: "Esquive →"),
                GameControl(kind: .tap(key: KeyID("KeyE"), at: at(0.291, 0.665)), label: "Main Ability"),
                GameControl(kind: .tap(key: KeyID("KeyR"), at: at(0.406, 0.620)), label: "Z / Ultra"),
                GameControl(kind: .tap(key: KeyID("KeyF"), at: at(0.91, 0.57)), label: "Rising Rush"),
                GameControl(kind: .tap(key: KeyID("Tab"), at: at(0.135, 0.79)), label: "Échange"),
                GameControl(kind: .tap(key: .escape, at: at(0.045, 0.152)), label: "Pause"),
            ])
    }

    /// Solo Leveling: Arise (paysage) : positions relevées sur un S24 (2340×1080) en combat de boss.
    /// ZQSD (WASD physiques) pour le joystick, Espace attaque (maintenir pour enchaîner), Maj esquive,
    /// 1-4 compétences ; la souris reste un doigt (glisser à droite pour la caméra).
    static let soloLevelingAriseID = UUID(uuidString: "5011E7E1-0000-4000-8000-0000005011E7")!
    static var soloLevelingArise: GameProfile {
        func at(_ x: Double, _ y: Double) -> NormalizedPoint { NormalizedPoint(x: x, y: y) }
        return GameProfile(
            id: soloLevelingAriseID, name: "Solo Leveling: Arise", packageName: "com.netmarble.sololv",
            controls: [
                GameControl(kind: .joystick(up: KeyID("KeyW"), down: KeyID("KeyS"), left: KeyID("KeyA"),
                                            right: KeyID("KeyD"), center: at(0.106, 0.722), radius: 0.06),
                            label: "Déplacement"),
                GameControl(kind: .tap(key: .space, at: at(0.893, 0.798)), label: "Attaque"),
                GameControl(kind: .tap(key: .shiftLeft, at: at(0.796, 0.798)), label: "Esquive"),
                GameControl(kind: .tap(key: KeyID("Digit1"), at: at(0.717, 0.632)), label: "Compétence 1"),
                GameControl(kind: .tap(key: KeyID("Digit2"), at: at(0.781, 0.632)), label: "Compétence 2"),
                GameControl(kind: .tap(key: KeyID("Digit3"), at: at(0.844, 0.632)), label: "Compétence 3"),
                GameControl(kind: .tap(key: KeyID("Digit4"), at: at(0.908, 0.632)), label: "Compétence 4"),
                GameControl(kind: .tap(key: KeyID("KeyE"), at: at(0.718, 0.803)), label: "Arme / Ultime"),
                GameControl(kind: .tap(key: KeyID("Tab"), at: at(0.811, 0.514)), label: "Cible"),
                GameControl(kind: .tap(key: .escape, at: at(0.978, 0.054)), label: "Pause"),
            ])
    }

    /// Profils ajoutés une seule fois à toute bibliothèque, même existante (supprimables ensuite).
    static var seeded: [GameProfile] { [soloLevelingArise, dragonBallLegends, pokemake] }

    /// Profils fournis pour démarrer vite (positions typiques en paysage, modifiables dans l'éditeur).
    static var starters: [GameProfile] {
        [
            GameProfile(
                name: "MOBA / Brawl (paysage)",
                controls: [
                    GameControl(kind: .joystick(up: KeyID("KeyW"), down: KeyID("KeyS"), left: KeyID("KeyA"),
                                                right: KeyID("KeyD"), center: NormalizedPoint(x: 0.14, y: 0.72),
                                                radius: 0.11), label: "Déplacement"),
                    GameControl(kind: .tap(key: .mouseLeft, at: NormalizedPoint(x: 0.86, y: 0.72)), label: "Attaque"),
                    GameControl(kind: .tap(key: KeyID("KeyE"), at: NormalizedPoint(x: 0.74, y: 0.80)), label: "Super"),
                    GameControl(kind: .tap(key: KeyID("KeyQ"), at: NormalizedPoint(x: 0.70, y: 0.62)), label: "Gadget"),
                    GameControl(kind: .tap(key: .space, at: NormalizedPoint(x: 0.92, y: 0.52)), label: "Hypercharge"),
                ]),
            GameProfile(
                name: "FPS / Battle royale (paysage)",
                controls: [
                    GameControl(kind: .joystick(up: KeyID("KeyW"), down: KeyID("KeyS"), left: KeyID("KeyA"),
                                                right: KeyID("KeyD"), center: NormalizedPoint(x: 0.15, y: 0.70),
                                                radius: 0.10), label: "Déplacement"),
                    GameControl(kind: .aim(center: NormalizedPoint(x: 0.62, y: 0.45), sensitivity: 1.0), label: "Caméra"),
                    GameControl(kind: .tap(key: .mouseLeft, at: NormalizedPoint(x: 0.88, y: 0.60)), label: "Tir"),
                    GameControl(kind: .tap(key: .mouseRight, at: NormalizedPoint(x: 0.93, y: 0.42)), label: "Viser"),
                    GameControl(kind: .tap(key: .space, at: NormalizedPoint(x: 0.92, y: 0.78)), label: "Saut"),
                    GameControl(kind: .tap(key: KeyID("KeyC"), at: NormalizedPoint(x: 0.85, y: 0.88)), label: "Accroupi"),
                    GameControl(kind: .tap(key: KeyID("KeyR"), at: NormalizedPoint(x: 0.78, y: 0.88)), label: "Recharger"),
                ],
                aimToggleKey: KeyID("Backquote")),
        ]
    }
}
