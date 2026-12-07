import XCTest
@testable import MiroirCore

final class KeymapEngineTests: XCTestCase {
    let frame = IntSize(width: 2000, height: 1000)
    let w = KeyID("KeyW"), a = KeyID("KeyA"), s = KeyID("KeyS"), d = KeyID("KeyD")

    func touches(_ msgs: [ControlMessage]) -> [(MotionAction, UInt64, IntPoint)] {
        msgs.compactMap {
            if case let .injectTouch(action, pointer, pos, _, _, _) = $0 { return (action, pointer, pos.point) }
            return nil
        }
    }

    func profile(_ controls: [ControlKind], aimKey: KeyID? = nil) -> GameProfile {
        GameProfile(name: "t", controls: controls.map { GameControl(kind: $0) }, aimToggleKey: aimKey)
    }

    func testTapHoldsWhileKeyIsDown() {
        var e = KeymapEngine(profile: profile([.tap(key: .space, at: NormalizedPoint(x: 0.5, y: 0.5))]), frame: frame)
        let down = touches(e.handle(.keyDown(.space), now: 0))
        XCTAssertEqual(down.count, 1)
        XCTAssertEqual(down[0].0, .down)
        XCTAssertEqual(down[0].1, KeymapEngine.pointer(forControlAt: 0))
        XCTAssertEqual(down[0].2, IntPoint(x: 1000, y: 500))
        XCTAssertTrue(e.handle(.keyDown(.space), now: 0.1).isEmpty, "répétition clavier ignorée")
        XCTAssertTrue(e.hasActiveTouches)
        let up = touches(e.handle(.keyUp(.space), now: 0.2))
        XCTAssertEqual(up.map(\.0), [.up])
        XCTAssertFalse(e.hasActiveTouches)
        XCTAssertTrue(e.handle(.keyUp(.space), now: 0.3).isEmpty)
    }

    func testTapPressureIsZeroOnRelease() {
        var e = KeymapEngine(profile: profile([.tap(key: .space, at: NormalizedPoint(x: 0.5, y: 0.5))]), frame: frame)
        _ = e.handle(.keyDown(.space), now: 0)
        guard case let .injectTouch(_, _, _, pressure, _, _) = e.handle(.keyUp(.space), now: 0)[0] else { return XCTFail() }
        XCTAssertEqual(pressure, 0)
    }

    func testTwoTapsUseDistinctPointersForMultitouch() {
        var e = KeymapEngine(profile: profile([
            .tap(key: .space, at: NormalizedPoint(x: 0.1, y: 0.1)),
            .tap(key: .mouseLeft, at: NormalizedPoint(x: 0.9, y: 0.9)),
        ]), frame: frame)
        let p1 = touches(e.handle(.keyDown(.space), now: 0))[0].1
        let p2 = touches(e.handle(.keyDown(.mouseLeft), now: 0))[0].1
        XCTAssertNotEqual(p1, p2)
    }

    func testJoystickDirectionsAndRelease() {
        let center = NormalizedPoint(x: 0.2, y: 0.7)
        var e = KeymapEngine(profile: profile([.joystick(up: w, down: s, left: a, right: d, center: center, radius: 0.1)]), frame: frame)
        let first = touches(e.handle(.keyDown(w), now: 0))
        XCTAssertEqual(first.map(\.0), [.down, .move])
        XCTAssertEqual(first[0].2, center.toDevice(frame))
        XCTAssertEqual(first[1].2, NormalizedPoint(x: 0.2, y: 0.6).toDevice(frame))

        let diag = touches(e.handle(.keyDown(d), now: 0.1))
        XCTAssertEqual(diag.map(\.0), [.move])
        XCTAssertGreaterThan(diag[0].2.x, first[1].2.x)
        XCTAssertGreaterThan(diag[0].2.y, first[1].2.y, "diagonale normalisée : moins haut qu'en pur haut")

        XCTAssertEqual(touches(e.handle(.keyUp(w), now: 0.2)).map(\.0), [.move])
        XCTAssertEqual(touches(e.handle(.keyUp(d), now: 0.3)).map(\.0), [.up])
        XCTAssertFalse(e.hasActiveTouches)
    }

    func testOpposedJoystickKeysCancelOut() {
        var e = KeymapEngine(profile: profile([.joystick(up: w, down: s, left: a, right: d,
                                                         center: NormalizedPoint(x: 0.2, y: 0.7), radius: 0.1)]), frame: frame)
        _ = e.handle(.keyDown(a), now: 0)
        XCTAssertEqual(touches(e.handle(.keyDown(d), now: 0)).map(\.0), [.up])
    }

    func testJoystickRadiusCorrectsAspectRatio() {
        var e = KeymapEngine(profile: profile([.joystick(up: w, down: s, left: a, right: d,
                                                         center: NormalizedPoint(x: 0.5, y: 0.5), radius: 0.1)]), frame: frame)
        let right = touches(e.handle(.keyDown(d), now: 0))[1].2
        _ = e.releaseAll()
        let up = touches(e.handle(.keyDown(w), now: 0))[1].2
        let c = NormalizedPoint(x: 0.5, y: 0.5).toDevice(frame)
        XCTAssertEqual(Double(right.x - c.x), Double(c.y - up.y), accuracy: 2, "cercle et non ellipse")
    }

    func testSwipeAnimatesThenLifts() {
        var e = KeymapEngine(profile: profile([.swipe(key: KeyID("KeyF"), from: NormalizedPoint(x: 0, y: 0.5),
                                                      to: NormalizedPoint(x: 1, y: 0.5), durationMs: 100)]), frame: frame)
        XCTAssertEqual(touches(e.handle(.keyDown(KeyID("KeyF")), now: 10)).map(\.0), [.down])
        let mid = touches(e.tick(now: 10.05))
        XCTAssertEqual(mid.map(\.0), [.move])
        XCTAssertEqual(mid[0].2.x, 1000, accuracy: 2)
        XCTAssertEqual(touches(e.tick(now: 10.2)).map(\.0), [.move, .up])
        XCTAssertTrue(e.tick(now: 11).isEmpty)
    }

    func testSwipeZeroDurationCompletesOnNextTick() {
        var e = KeymapEngine(profile: profile([.swipe(key: KeyID("KeyF"), from: NormalizedPoint(x: 0, y: 0),
                                                      to: NormalizedPoint(x: 1, y: 1), durationMs: 0)]), frame: frame)
        _ = e.handle(.keyDown(KeyID("KeyF")), now: 0)
        XCTAssertEqual(touches(e.tick(now: 0)).map(\.0), [.move, .up])
    }

    func testAimRequiresToggleAndRecentersAtLeash() {
        let toggle = KeyID("Backquote")
        var e = KeymapEngine(profile: profile([.aim(center: NormalizedPoint(x: 0.6, y: 0.5), sensitivity: 1)], aimKey: toggle), frame: frame)
        XCTAssertTrue(e.handle(.mouseDelta(Vec2(x: 10, y: 0)), now: 0).isEmpty, "visée inactive")
        _ = e.handle(.keyDown(toggle), now: 0)
        XCTAssertTrue(e.isAiming)
        XCTAssertEqual(touches(e.handle(.mouseDelta(Vec2(x: 14, y: 0)), now: 0)).map(\.0), [.down, .move])
        XCTAssertEqual(touches(e.handle(.mouseDelta(Vec2(x: 14, y: 0)), now: 0)).map(\.0), [.move])
        // Grand mouvement : relève et recentre.
        XCTAssertEqual(touches(e.handle(.mouseDelta(Vec2(x: 0, y: 600)), now: 0)).map(\.0), [.up, .down, .move])
        _ = e.handle(.keyUp(toggle), now: 0)
        XCTAssertEqual(touches(e.handle(.keyDown(toggle), now: 1)).map(\.0), [.up])
        XCTAssertFalse(e.isAiming)
        XCTAssertFalse(e.hasActiveTouches)
    }

    func testAimToggleWithoutAimControlDoesNothing() {
        let toggle = KeyID("Backquote")
        var e = KeymapEngine(profile: profile([], aimKey: toggle), frame: frame)
        _ = e.handle(.keyDown(toggle), now: 0)
        XCTAssertFalse(e.isAiming)
    }

    func testReleaseAllLiftsEveryFinger() {
        var e = KeymapEngine(profile: profile([
            .tap(key: .space, at: NormalizedPoint(x: 0.1, y: 0.1)),
            .joystick(up: w, down: s, left: a, right: d, center: NormalizedPoint(x: 0.2, y: 0.7), radius: 0.1),
            .swipe(key: KeyID("KeyF"), from: NormalizedPoint(x: 0, y: 0), to: NormalizedPoint(x: 1, y: 1), durationMs: 500),
            .aim(center: NormalizedPoint(x: 0.6, y: 0.5), sensitivity: 1),
        ], aimKey: KeyID("Backquote")), frame: frame)
        _ = e.handle(.keyDown(.space), now: 0)
        _ = e.handle(.keyDown(w), now: 0)
        _ = e.handle(.keyDown(KeyID("KeyF")), now: 0)
        _ = e.handle(.keyDown(KeyID("Backquote")), now: 0)
        _ = e.handle(.mouseDelta(Vec2(x: 1, y: 1)), now: 0)
        let released = touches(e.releaseAll())
        XCTAssertEqual(released.count, 4)
        XCTAssertTrue(released.allSatisfy { $0.0 == .up })
        XCTAssertFalse(e.hasActiveTouches)
        XCTAssertFalse(e.isAiming)
        // Après relâchement, appuyer de nouveau fonctionne (l'état des touches est remis à zéro).
        XCTAssertEqual(touches(e.handle(.keyDown(.space), now: 1)).map(\.0), [.down])
    }

    func testRotationReleasesAndUsesNewFrame() {
        var e = KeymapEngine(profile: profile([.tap(key: .space, at: NormalizedPoint(x: 1, y: 1))]), frame: frame)
        _ = e.handle(.keyDown(.space), now: 0)
        XCTAssertEqual(touches(e.updateFrame(IntSize(width: 1000, height: 2000))).map(\.0), [.up])
        XCTAssertTrue(e.updateFrame(IntSize(width: 1000, height: 2000)).isEmpty)
        XCTAssertEqual(touches(e.handle(.keyDown(.space), now: 0))[0].2, IntPoint(x: 999, y: 1999))
    }

    func testSetProfileReleasesAndHandlesReflectNewProfile() {
        var e = KeymapEngine(profile: profile([.tap(key: .space, at: NormalizedPoint(x: 0, y: 0))]), frame: frame)
        _ = e.handle(.keyDown(.space), now: 0)
        XCTAssertTrue(e.handles(.space))
        XCTAssertEqual(e.setProfile(profile([.tap(key: KeyID("KeyE"), at: NormalizedPoint(x: 0, y: 0))])).count, 1)
        XCTAssertFalse(e.handles(.space))
        XCTAssertTrue(e.handles(KeyID("KeyE")))
    }

    func testStarterProfilesHaveNoConflicts() {
        for p in GameProfile.starters { XCTAssertTrue(p.conflictingKeys.isEmpty, p.name) }
    }

    func testConflictDetection() {
        let p = profile([.tap(key: .space, at: NormalizedPoint(x: 0, y: 0)),
                         .swipe(key: .space, from: NormalizedPoint(x: 0, y: 0), to: NormalizedPoint(x: 1, y: 1), durationMs: 1)])
        XCTAssertEqual(p.conflictingKeys, [.space])
    }

    func testControlKindMetadata() {
        let kinds: [ControlKind] = [
            .tap(key: .space, at: NormalizedPoint(x: 0.1, y: 0.2)),
            .joystick(up: w, down: s, left: a, right: d, center: NormalizedPoint(x: 0.3, y: 0.4), radius: 0.1),
            .swipe(key: .space, from: NormalizedPoint(x: 0.5, y: 0.6), to: NormalizedPoint(x: 1, y: 1), durationMs: 1),
            .aim(center: NormalizedPoint(x: 0.7, y: 0.8), sensitivity: 1),
        ]
        XCTAssertEqual(kinds.map(\.keys.count), [1, 4, 1, 0])
        XCTAssertEqual(kinds.map(\.anchor.x), [0.1, 0.3, 0.5, 0.7])
        XCTAssertEqual(Set(kinds.map(\.displayName)).count, 4)
    }
}
