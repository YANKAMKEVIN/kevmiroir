import XCTest
@testable import MiroirCore

final class TouchModeTests: XCTestCase {
    let frame = IntSize(width: 1000, height: 2000)
    var lb: Letterbox { Letterbox(frame: frame, viewWidth: 500, viewHeight: 1000) }

    func testClickDragRelease() {
        var t = TouchModeTranslator(letterbox: lb)
        guard case let .injectTouch(a1, id, pos, p1, _, _) = t.mouseDown(.primary, at: Vec2(x: 250, y: 500))[0] else { return XCTFail() }
        XCTAssertEqual(a1, .down); XCTAssertEqual(id, PointerID.genericFinger); XCTAssertEqual(p1, 1)
        XCTAssertEqual(pos.point, IntPoint(x: 500, y: 1000))
        XCTAssertEqual(t.mouseDragged(to: Vec2(x: 260, y: 500)).count, 1)
        XCTAssertTrue(t.mouseDragged(to: Vec2(x: 260, y: 500)).isEmpty, "pas de doublon")
        guard case let .injectTouch(a3, _, _, p3, _, _) = t.mouseUp(.primary, at: Vec2(x: 600, y: 500))[0] else { return XCTFail() }
        XCTAssertEqual(a3, .up); XCTAssertEqual(p3, 0)
        XCTAssertTrue(t.mouseUp(.primary, at: Vec2(x: 1, y: 1)).isEmpty)
        XCTAssertTrue(t.mouseDragged(to: Vec2(x: 1, y: 1)).isEmpty)
    }

    func testClickOutsideVideoIsIgnored() {
        let wide = Letterbox(frame: frame, viewWidth: 2000, viewHeight: 1000)
        var t = TouchModeTranslator(letterbox: wide)
        XCTAssertTrue(t.mouseDown(.primary, at: Vec2(x: 10, y: 500)).isEmpty)
        XCTAssertTrue(t.scroll(at: Vec2(x: 10, y: 500), dx: 0, dy: 1).isEmpty)
    }

    func testRightAndMiddleButtons() {
        var t = TouchModeTranslator(letterbox: lb)
        XCTAssertEqual(t.mouseDown(.secondary, at: .zero), [.backOrScreenOn(action: .down)])
        XCTAssertEqual(t.mouseUp(.secondary, at: .zero), [.backOrScreenOn(action: .up)])
        XCTAssertEqual(t.mouseDown(.middle, at: .zero), [.injectKeycode(action: .down, keycode: .home)])
        XCTAssertEqual(t.mouseUp(.middle, at: .zero), [.injectKeycode(action: .up, keycode: .home)])
    }

    func testScroll() {
        let t = TouchModeTranslator(letterbox: lb)
        XCTAssertEqual(t.scroll(at: Vec2(x: 10, y: 10), dx: 0, dy: -1).count, 1)
        XCTAssertTrue(t.scroll(at: Vec2(x: 10, y: 10), dx: 0, dy: 0).isEmpty)
    }

    func testCancelLiftsFinger() {
        var t = TouchModeTranslator(letterbox: lb)
        _ = t.mouseDown(.primary, at: Vec2(x: 10, y: 10))
        XCTAssertEqual(t.cancel().count, 1)
        XCTAssertTrue(t.cancel().isEmpty)
    }

    func testPrintableKeysBecomeText() {
        XCTAssertEqual(TouchModeTranslator.key(KeyID("KeyQ"), down: true, text: "a", modifiers: []), [.injectText("a")])
        XCTAssertEqual(TouchModeTranslator.key(KeyID("Digit2"), down: true, text: "é", modifiers: []), [.injectText("é")])
        XCTAssertTrue(TouchModeTranslator.key(KeyID("KeyQ"), down: false, text: "a", modifiers: []).isEmpty)
    }

    func testSpecialKeysAndShortcutsBecomeKeycodes() {
        XCTAssertEqual(TouchModeTranslator.key(KeyID("Enter"), down: true, text: "\r", modifiers: []),
                       [.injectKeycode(action: .down, keycode: .enter)])
        XCTAssertEqual(TouchModeTranslator.key(KeyID("Backspace"), down: false, text: "\u{7F}", modifiers: []),
                       [.injectKeycode(action: .up, keycode: .del)])
        XCTAssertEqual(TouchModeTranslator.key(KeyID("KeyA"), down: true, text: "a", modifiers: [.ctrlOn]),
                       [.injectKeycode(action: .down, keycode: AndroidKeycode(rawValue: 29), metaState: [.ctrlOn])])
        XCTAssertTrue(TouchModeTranslator.key(KeyID("MetaLeft"), down: true, text: nil, modifiers: []).isEmpty)
    }
}

final class GameKeyTests: XCTestCase {
    func testLettersAreRealKeysNotText() {
        XCTAssertEqual(TouchModeTranslator.gameKey(KeyID("KeyW"), down: true, modifiers: []),
                       [.injectKeycode(action: .down, keycode: AndroidKeycode(rawValue: 51))])
        XCTAssertEqual(TouchModeTranslator.gameKey(KeyID("KeyW"), down: false, modifiers: []),
                       [.injectKeycode(action: .up, keycode: AndroidKeycode(rawValue: 51))])
        XCTAssertEqual(TouchModeTranslator.gameKey(.shiftLeft, down: true, modifiers: [.shiftOn]),
                       [.injectKeycode(action: .down, keycode: .shiftLeft, metaState: [.shiftOn])])
        XCTAssertEqual(TouchModeTranslator.gameKey(.escape, down: true, modifiers: []),
                       [.injectKeycode(action: .down, keycode: .escape)])
        XCTAssertTrue(TouchModeTranslator.gameKey(KeyID("MetaLeft"), down: true, modifiers: []).isEmpty)
    }
}

final class KeyLabelTests: XCTestCase {
    func testAZERTYLettersComeFromLayout() {
        let azerty: [String: String] = ["KeyQ": "a", "KeyW": "z", "KeyA": "q", "KeyM": ",", "Semicolon": "m"]
        let lookup: (KeyID) -> String? = { azerty[$0.rawValue] }
        XCTAssertEqual(KeyID("KeyW").label(layoutCharacter: lookup), "Z")
        XCTAssertEqual(KeyID("KeyA").label(layoutCharacter: lookup), "Q")
        XCTAssertEqual(KeyID("Semicolon").label(layoutCharacter: lookup), "M")
        XCTAssertEqual(KeyID("Digit1").label(layoutCharacter: { _ in "&" }), "1", "les chiffres gardent leur numéro")
        XCTAssertEqual(KeyID.space.label(layoutCharacter: { _ in " " }), "Espace")
        XCTAssertEqual(KeyID("KeyD").label(layoutCharacter: { _ in nil }), "D", "repli sans disposition")
        XCTAssertEqual(KeyID("KeyD").label(layoutCharacter: { _ in "\u{10}" }), "D", "caractère de contrôle ignoré")
    }

    func testMacKeyCodeRoundTrip() {
        for (code, key) in MacKeyCodes.table { XCTAssertEqual(MacKeyCodes.macKeyCode(for: key), code) }
        XCTAssertNil(MacKeyCodes.macKeyCode(for: .mouseLeft))
    }

    func testFriendlyModelNames() {
        XCTAssertEqual(ADBDevice.friendlyName(forModel: "SM-S921B"), "Galaxy S24")
        XCTAssertEqual(ADBDevice.friendlyName(forModel: "SM_A175F"), "Galaxy A17")
        XCTAssertNil(ADBDevice.friendlyName(forModel: "sdk_gphone64_arm64"))
    }
}

final class GameKeyLayoutTests: XCTestCase {
    private func code(_ key: String, _ char: String?) -> AndroidKeycode? {
        TouchModeTranslator.gameKeycode(for: KeyID(key), layoutCharacter: char)
    }

    func testAzertyLettersFollowWhatIsPrinted() {
        // AZERTY : la touche « M » est à la place du point-virgule QWERTY.
        XCTAssertEqual(code("Semicolon", "m"), .letter("M"))
        XCTAssertEqual(code("KeyQ", "a"), .letter("A"))
        XCTAssertEqual(code("KeyM", ","), .comma, "la virgule AZERTY envoie une virgule")
        XCTAssertEqual(code("Comma", ";"), .semicolon)
    }

    func testMovementKeysStayPhysical() {
        // ZQSD sur AZERTY = WASD physiques : le jeu doit recevoir W/A/S/D.
        XCTAssertEqual(code("KeyW", "z"), .letter("W"))
        XCTAssertEqual(code("KeyA", "q"), .letter("A"))
        XCTAssertEqual(code("KeyS", "s"), .letter("S"))
        XCTAssertEqual(code("KeyD", "d"), .letter("D"))
    }

    func testFallbacks() {
        XCTAssertEqual(code("KeyE", nil), .letter("E"), "sans disposition connue : position QWERTY")
        XCTAssertEqual(code("Digit1", "&"), .digit(1), "rangée des chiffres AZERTY")
        XCTAssertEqual(code("KeyE", "é"), .letter("E"), "caractère non ASCII ignoré")
        XCTAssertEqual(code("Escape", nil), .escape)
        XCTAssertEqual(code("ArrowLeft", nil), .dpadLeft)
        XCTAssertEqual(TouchModeTranslator.gameKey(KeyID("Semicolon"), down: true, modifiers: [], layoutCharacter: "m"),
                       [.injectKeycode(action: .down, keycode: .letter("M")!)])
    }
}

final class KeyPressTrackerTests: XCTestCase {
    func testReleasesEverythingStillHeld() {
        var t = KeyPressTracker()
        t.observe([.injectKeycode(action: .down, keycode: .dpadLeft)])
        t.observe([.injectKeycode(action: .down, keycode: .shiftLeft), .injectText("x")])
        t.observe([.injectKeycode(action: .down, keycode: .dpadLeft)]) // répétition : une seule fois
        XCTAssertEqual(t.heldKeycodes, [.dpadLeft, .shiftLeft])
        XCTAssertEqual(t.releaseAll(), [.injectKeycode(action: .up, keycode: .shiftLeft),
                                        .injectKeycode(action: .up, keycode: .dpadLeft)])
        XCTAssertTrue(t.isEmpty)
        XCTAssertEqual(t.releaseAll(), [])
    }

    func testReleasedKeysAreForgotten() {
        var t = KeyPressTracker()
        t.observe([.injectKeycode(action: .down, keycode: .escape), .injectKeycode(action: .up, keycode: .escape)])
        XCTAssertTrue(t.isEmpty)
        XCTAssertEqual(t.releaseAll(), [])
    }
}
