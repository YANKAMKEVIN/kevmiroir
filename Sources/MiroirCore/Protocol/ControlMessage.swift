/// Position d'un événement, exprimée dans le repère de la vidéo reçue.
/// scrcpy-server ignore l'événement si `frameSize` ne correspond plus à la taille courante
/// (par exemple juste après une rotation) — c'est voulu.
public struct DevicePosition: Equatable, Sendable {
    public var point: IntPoint
    public var frameSize: IntSize

    public init(point: IntPoint, frameSize: IntSize) {
        self.point = point
        self.frameSize = frameSize
    }
}

/// Actions Android `MotionEvent`.
public enum MotionAction: UInt8, Sendable {
    case down = 0, up = 1, move = 2, cancel = 3
    case hoverMove = 7
}

/// Actions Android `KeyEvent`.
public enum KeyAction: UInt8, Sendable {
    case down = 0, up = 1
}

/// Identifiants de pointeurs réservés par scrcpy.
public enum PointerID {
    public static let mouse: UInt64 = UInt64.max            // -1
    public static let genericFinger: UInt64 = UInt64.max - 1 // -2
    public static let virtualFinger: UInt64 = UInt64.max - 2 // -3
    /// Premier identifiant libre pour les doigts virtuels du mapping de touches.
    public static let mappingBase: UInt64 = 0x1000
}

/// Messages envoyés du Mac vers le téléphone (socket de contrôle), protocole scrcpy-server v5.
public enum ControlMessage: Equatable, Sendable {
    case injectKeycode(action: KeyAction, keycode: AndroidKeycode, repeatCount: UInt32 = 0, metaState: AndroidMetaState = [])
    case injectText(String)
    case injectTouch(action: MotionAction, pointerID: UInt64, position: DevicePosition, pressure: Double, actionButton: UInt32 = 0, buttons: UInt32 = 0)
    case injectScroll(position: DevicePosition, horizontal: Double, vertical: Double, buttons: UInt32 = 0)
    case backOrScreenOn(action: KeyAction)
    case expandNotificationPanel
    case expandSettingsPanel
    case collapsePanels
    case getClipboard(copyKey: UInt8 = 0)
    case setClipboard(sequence: UInt64, text: String, paste: Bool)
    case setDisplayPower(on: Bool)
    case rotateDevice
    case startApp(name: String)
    case resetVideo

    /// Limite imposée par le serveur pour `injectText`.
    public static let injectTextMaxLength = 300

    public var typeCode: UInt8 {
        switch self {
        case .injectKeycode: return 0
        case .injectText: return 1
        case .injectTouch: return 2
        case .injectScroll: return 3
        case .backOrScreenOn: return 4
        case .expandNotificationPanel: return 5
        case .expandSettingsPanel: return 6
        case .collapsePanels: return 7
        case .getClipboard: return 8
        case .setClipboard: return 9
        case .setDisplayPower: return 10
        case .rotateDevice: return 11
        case .startApp: return 16
        case .resetVideo: return 17
        }
    }

    /// Sérialise le message à l'octet près, comme `ControlMessageReader.java` l'attend.
    public func encode() -> [UInt8] {
        var w = ByteWriter()
        w.u8(typeCode)
        switch self {
        case let .injectKeycode(action, keycode, repeatCount, metaState):
            w.u8(action.rawValue)
            w.u32(keycode.rawValue)
            w.u32(repeatCount)
            w.u32(metaState.rawValue)
        case let .injectText(text):
            let utf8 = Self.truncatedUTF8(text, maxBytes: Self.injectTextMaxLength)
            w.u32(UInt32(utf8.count))
            w.raw(utf8)
        case let .injectTouch(action, pointerID, position, pressure, actionButton, buttons):
            w.u8(action.rawValue)
            w.u64(pointerID)
            Self.write(position, into: &w)
            w.u16(FixedPoint.u16(pressure))
            w.u32(actionButton)
            w.u32(buttons)
        case let .injectScroll(position, horizontal, vertical, buttons):
            Self.write(position, into: &w)
            // Le serveur multiplie par 16 : on normalise dans [-1, 1].
            w.i16(FixedPoint.i16(horizontal / 16))
            w.i16(FixedPoint.i16(vertical / 16))
            w.u32(buttons)
        case let .backOrScreenOn(action):
            w.u8(action.rawValue)
        case .expandNotificationPanel, .expandSettingsPanel, .collapsePanels, .rotateDevice, .resetVideo:
            break
        case let .getClipboard(copyKey):
            w.u8(copyKey)
        case let .setClipboard(sequence, text, paste):
            w.u64(sequence)
            w.u8(paste ? 1 : 0)
            let utf8 = Array(text.utf8)
            w.u32(UInt32(utf8.count))
            w.raw(utf8)
        case let .setDisplayPower(on):
            w.u8(on ? 1 : 0)
        case let .startApp(name):
            let utf8 = Self.truncatedUTF8(name, maxBytes: 255)
            w.u8(UInt8(utf8.count))
            w.raw(utf8)
        }
        return w.bytes
    }

    private static func write(_ p: DevicePosition, into w: inout ByteWriter) {
        w.i32(Int32(clamping: p.point.x))
        w.i32(Int32(clamping: p.point.y))
        w.u16(UInt16(clamping: p.frameSize.width))
        w.u16(UInt16(clamping: p.frameSize.height))
    }

    /// Tronque sans couper un caractère UTF-8 en deux.
    static func truncatedUTF8(_ s: String, maxBytes: Int) -> [UInt8] {
        var out: [UInt8] = []
        for scalar in s.unicodeScalars {
            let bytes = Array(String(scalar).utf8)
            if out.count + bytes.count > maxBytes { break }
            out.append(contentsOf: bytes)
        }
        return out
    }
}
