import Carbon
import MiroirCore

/// Interroge la disposition clavier active (AZERTY, QWERTY…) pour afficher les vraies lettres.
public enum KeyboardLayout {
    public static func character(for key: KeyID) -> String? {
        guard let code = MacKeyCodes.macKeyCode(for: key),
              let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        return data.withUnsafeBytes { buffer -> String? in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeys: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, chars.count, &length, &chars)
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: chars, count: length)
        }
    }

    /// Libellé d'une touche tel qu'il est gravé sur le clavier de l'utilisateur.
    public static func label(_ key: KeyID) -> String { key.label(layoutCharacter: character(for:)) }
}
