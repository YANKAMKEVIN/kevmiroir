import Foundation

/// Identifiant stable d'une touche physique ou d'un bouton de souris, indépendant de la
/// disposition clavier (AZERTY/QWERTY) — même convention que `KeyboardEvent.code` du web.
/// C'est ce qui est enregistré dans les profils de jeu.
public struct KeyID: RawRepresentable, Hashable, Codable, Sendable, Comparable, CustomStringConvertible {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ raw: String) { self.rawValue = raw }

    public static func < (a: KeyID, b: KeyID) -> Bool { a.rawValue < b.rawValue }
    public var description: String { rawValue }

    public static let mouseLeft = KeyID("MouseLeft")
    public static let mouseRight = KeyID("MouseRight")
    public static let mouseMiddle = KeyID("MouseMiddle")
    public static let space = KeyID("Space")
    public static let escape = KeyID("Escape")
    public static let shiftLeft = KeyID("ShiftLeft")

    public var isMouse: Bool { rawValue.hasPrefix("Mouse") }

    /// Touches dont le caractère dépend de la disposition clavier (AZERTY : KeyQ physique = « A »).
    public var isLayoutDependent: Bool {
        rawValue.hasPrefix("Key") || ["Minus", "Equal", "BracketLeft", "BracketRight", "Backslash", "Semicolon",
                                      "Quote", "Comma", "Period", "Slash", "Backquote", "IntlBackslash"].contains(rawValue)
    }

    /// Libellé adapté à la disposition de l'utilisateur : `layoutCharacter` renvoie le caractère
    /// que produit la touche physique (fourni par le système sur Mac).
    public func label(layoutCharacter: (KeyID) -> String?) -> String {
        guard isLayoutDependent, let c = layoutCharacter(self)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !c.isEmpty, c.unicodeScalars.allSatisfy({ $0.value >= 0x21 }) else { return shortLabel }
        return c.uppercased()
    }

    /// Libellé court affiché sur les pastilles de l'éditeur (adapté au clavier français).
    public var shortLabel: String {
        switch rawValue {
        case "MouseLeft": return "Clic G"
        case "MouseRight": return "Clic D"
        case "MouseMiddle": return "Clic M"
        case "Space": return "Espace"
        case "Escape": return "Échap"
        case "Enter": return "Entrée"
        case "Tab": return "Tab"
        case "Backspace": return "⌫"
        case "ShiftLeft", "ShiftRight": return "⇧"
        case "ControlLeft", "ControlRight": return "Ctrl"
        case "AltLeft", "AltRight": return "⌥"
        case "MetaLeft", "MetaRight": return "⌘"
        case "CapsLock": return "Verr. Maj"
        case "ArrowUp": return "↑"
        case "ArrowDown": return "↓"
        case "ArrowLeft": return "←"
        case "ArrowRight": return "→"
        default:
            if rawValue.hasPrefix("Key") { return String(rawValue.dropFirst(3)) }
            if rawValue.hasPrefix("Digit") { return String(rawValue.dropFirst(5)) }
            return rawValue
        }
    }
}

/// Table des codes de touches virtuels macOS (`kVK_*`, indépendants de la disposition) → KeyID.
public enum MacKeyCodes {
    public static let table: [UInt16: KeyID] = {
        var t: [UInt16: KeyID] = [:]
        let letters: [(UInt16, String)] = [
            (0x00, "A"), (0x0B, "B"), (0x08, "C"), (0x02, "D"), (0x0E, "E"), (0x03, "F"), (0x05, "G"),
            (0x04, "H"), (0x22, "I"), (0x26, "J"), (0x28, "K"), (0x25, "L"), (0x2E, "M"), (0x2D, "N"),
            (0x1F, "O"), (0x23, "P"), (0x0C, "Q"), (0x0F, "R"), (0x01, "S"), (0x11, "T"), (0x20, "U"),
            (0x09, "V"), (0x0D, "W"), (0x07, "X"), (0x10, "Y"), (0x06, "Z"),
        ]
        for (code, l) in letters { t[code] = KeyID("Key\(l)") }
        let digits: [(UInt16, Int)] = [(0x1D, 0), (0x12, 1), (0x13, 2), (0x14, 3), (0x15, 4), (0x17, 5),
                                       (0x16, 6), (0x1A, 7), (0x1C, 8), (0x19, 9)]
        for (code, d) in digits { t[code] = KeyID("Digit\(d)") }
        let others: [(UInt16, String)] = [
            (0x24, "Enter"), (0x30, "Tab"), (0x31, "Space"), (0x33, "Backspace"), (0x35, "Escape"),
            (0x37, "MetaLeft"), (0x36, "MetaRight"), (0x38, "ShiftLeft"), (0x3C, "ShiftRight"),
            (0x39, "CapsLock"), (0x3A, "AltLeft"), (0x3D, "AltRight"), (0x3B, "ControlLeft"),
            (0x3E, "ControlRight"), (0x7B, "ArrowLeft"), (0x7C, "ArrowRight"), (0x7D, "ArrowDown"),
            (0x7E, "ArrowUp"), (0x1B, "Minus"), (0x18, "Equal"), (0x21, "BracketLeft"),
            (0x1E, "BracketRight"), (0x2A, "Backslash"), (0x29, "Semicolon"), (0x27, "Quote"),
            (0x2B, "Comma"), (0x2F, "Period"), (0x2C, "Slash"), (0x32, "Backquote"), (0x0A, "IntlBackslash"),
            (0x73, "Home"), (0x77, "End"), (0x74, "PageUp"), (0x79, "PageDown"), (0x75, "Delete"),
        ]
        for (code, name) in others { t[code] = KeyID(name) }
        let fkeys: [(UInt16, Int)] = [(0x7A, 1), (0x78, 2), (0x63, 3), (0x76, 4), (0x60, 5), (0x61, 6),
                                      (0x62, 7), (0x64, 8), (0x65, 9), (0x6D, 10), (0x67, 11), (0x6F, 12)]
        for (code, n) in fkeys { t[code] = KeyID("F\(n)") }
        return t
    }()

    public static func keyID(forMacKeyCode code: UInt16) -> KeyID? { table[code] }

    private static let reverse: [KeyID: UInt16] = Dictionary(uniqueKeysWithValues: table.map { ($1, $0) })

    /// Code macOS de la touche physique (pour demander au système ce qu'elle affiche).
    public static func macKeyCode(for key: KeyID) -> UInt16? { reverse[key] }

    /// KeyID → code Android, pour le mode « clavier » (taper du texte, menus).
    public static func androidKeycode(for key: KeyID) -> AndroidKeycode? {
        let r = key.rawValue
        if r.hasPrefix("Key"), r.count == 4, let c = r.last { return AndroidKeycode.letter(c) }
        if r.hasPrefix("Digit"), let d = Int(r.dropFirst(5)) { return AndroidKeycode.digit(d) }
        if r.hasPrefix("F"), let n = Int(r.dropFirst(1)) { return AndroidKeycode.function(n) }
        switch r {
        case "Enter": return .enter
        case "Tab": return .tab
        case "Space": return .space
        case "Backspace": return .del
        case "Delete": return .forwardDel
        case "Escape": return .escape
        case "ShiftLeft": return .shiftLeft
        case "ShiftRight": return .shiftRight
        case "ControlLeft": return .ctrlLeft
        case "ControlRight": return .ctrlRight
        case "AltLeft": return .altLeft
        case "AltRight": return .altRight
        case "CapsLock": return .capsLock
        case "ArrowUp": return .dpadUp
        case "ArrowDown": return .dpadDown
        case "ArrowLeft": return .dpadLeft
        case "ArrowRight": return .dpadRight
        case "Minus": return .minus
        case "Equal": return .equals
        case "BracketLeft": return .leftBracket
        case "BracketRight": return .rightBracket
        case "Backslash": return .backslash
        case "Semicolon": return .semicolon
        case "Quote": return .apostrophe
        case "Comma": return .comma
        case "Period": return .period
        case "Slash": return .slash
        case "Backquote": return .grave
        case "Home": return .moveHome
        case "End": return .moveEnd
        case "PageUp": return .pageUp
        case "PageDown": return .pageDown
        default: return nil
        }
    }
}
