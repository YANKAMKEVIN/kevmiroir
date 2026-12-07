/// Codes de touches Android (`KeyEvent.KEYCODE_*`) utilisés par KevMiroir.
public struct AndroidKeycode: RawRepresentable, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let home = Self(rawValue: 3)
    public static let back = Self(rawValue: 4)
    public static let dpadUp = Self(rawValue: 19)
    public static let dpadDown = Self(rawValue: 20)
    public static let dpadLeft = Self(rawValue: 21)
    public static let dpadRight = Self(rawValue: 22)
    public static let volumeUp = Self(rawValue: 24)
    public static let volumeDown = Self(rawValue: 25)
    public static let power = Self(rawValue: 26)
    public static let comma = Self(rawValue: 55)
    public static let period = Self(rawValue: 56)
    public static let altLeft = Self(rawValue: 57)
    public static let altRight = Self(rawValue: 58)
    public static let shiftLeft = Self(rawValue: 59)
    public static let shiftRight = Self(rawValue: 60)
    public static let tab = Self(rawValue: 61)
    public static let space = Self(rawValue: 62)
    public static let enter = Self(rawValue: 66)
    public static let del = Self(rawValue: 67)          // Retour arrière
    public static let grave = Self(rawValue: 68)
    public static let minus = Self(rawValue: 69)
    public static let equals = Self(rawValue: 70)
    public static let leftBracket = Self(rawValue: 71)
    public static let rightBracket = Self(rawValue: 72)
    public static let backslash = Self(rawValue: 73)
    public static let semicolon = Self(rawValue: 74)
    public static let apostrophe = Self(rawValue: 75)
    public static let slash = Self(rawValue: 76)
    public static let menu = Self(rawValue: 82)
    public static let pageUp = Self(rawValue: 92)
    public static let pageDown = Self(rawValue: 93)
    public static let escape = Self(rawValue: 111)
    public static let forwardDel = Self(rawValue: 112)
    public static let ctrlLeft = Self(rawValue: 113)
    public static let ctrlRight = Self(rawValue: 114)
    public static let capsLock = Self(rawValue: 115)
    public static let metaLeft = Self(rawValue: 117)
    public static let metaRight = Self(rawValue: 118)
    public static let moveHome = Self(rawValue: 122)
    public static let moveEnd = Self(rawValue: 123)
    public static let appSwitch = Self(rawValue: 187)

    /// A…Z → 29…54.
    public static func letter(_ c: Character) -> Self? {
        guard let a = c.uppercased().unicodeScalars.first, a.value >= 65, a.value <= 90 else { return nil }
        return Self(rawValue: 29 + a.value - 65)
    }
    /// 0…9 → 7…16.
    public static func digit(_ d: Int) -> Self? {
        guard (0...9).contains(d) else { return nil }
        return Self(rawValue: 7 + UInt32(d))
    }
    /// F1…F12 → 131…142.
    public static func function(_ n: Int) -> Self? {
        guard (1...12).contains(n) else { return nil }
        return Self(rawValue: 130 + UInt32(n))
    }
}

/// Modificateurs Android (`KeyEvent.META_*`).
public struct AndroidMetaState: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let shiftOn = Self(rawValue: 0x1)
    public static let altOn = Self(rawValue: 0x2)
    public static let ctrlOn = Self(rawValue: 0x1000)
    public static let metaOn = Self(rawValue: 0x10000)
}
