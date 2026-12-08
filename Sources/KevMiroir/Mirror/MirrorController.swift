import AppKit
import Combine
import MiroirCore
import MiroirMac

/// Pilote les entrées pendant une partie : mode tactile, mode jeu (mapping) ou édition.
@MainActor
final class MirrorController: ObservableObject {
    enum Mode: Equatable { case touch, game, edit }

    @Published private(set) var mode: Mode = .touch
    @Published private(set) var profile: GameProfile?
    @Published private(set) var isAiming = false
    @Published private(set) var videoSize: IntSize?
    @Published var selectedControlID: UUID?
    @Published var waitingForKey: KeyCapture?
    @Published var showHelp = true

    /// Ce qu'on attend comme touche dans l'éditeur.
    enum KeyCapture: Equatable { case single(UUID), joystick(UUID, slot: Int), aimToggle }

    var onProfileEdited: ((GameProfile) -> Void)?

    private(set) weak var session: MirrorSession?
    private var engine: KeymapEngine?
    private var touch: TouchModeTranslator?
    /// Touches Android enfoncées, relâchées d'office quand la fenêtre perd le focus.
    private var heldKeys = KeyPressTracker()
    private var viewSize: CGSize = .zero
    private var tickTimer: Timer?
    private var bag: Set<AnyCancellable> = []

    // MARK: - Cycle de vie

    func attach(session: MirrorSession, profile: GameProfile?) {
        self.session = session
        self.profile = profile
        mode = profile?.isPlayable == true ? .game : .touch
        bag = []
        session.$videoSize.compactMap { $0 }.sink { [weak self] size in self?.videoSizeChanged(size) }.store(in: &bag)
        tickTimer?.invalidate()
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func detach() {
        releaseEverything()
        tickTimer?.invalidate()
        tickTimer = nil
        session = nil
        engine = nil
        touch = nil
        videoSize = nil
        bag = []
    }

    func setProfile(_ p: GameProfile?) {
        if var e = engine, let p { send(e.setProfile(p)); engine = e } else { releaseEverything(); engine = nil }
        profile = p
        rebuild()
        if p == nil, mode == .game { mode = .touch }
    }

    func viewResized(_ size: CGSize) {
        viewSize = size
        rebuild()
    }

    private func videoSizeChanged(_ size: IntSize) {
        if var e = engine { send(e.updateFrame(size)); engine = e }
        videoSize = size
        rebuild()
    }

    private func rebuild() {
        guard let frame = videoSize else { return }
        let lb = Letterbox(frame: frame, viewWidth: Double(viewSize.width), viewHeight: Double(viewSize.height))
        if touch == nil { touch = TouchModeTranslator(letterbox: lb) } else { touch?.letterbox = lb }
        if let p = profile {
            if engine == nil { engine = KeymapEngine(profile: p, frame: frame) }
            else if engine?.profile != p { var e = engine!; send(e.setProfile(p)); engine = e }
        }
    }

    var letterbox: Letterbox? { touch?.letterbox }

    // MARK: - Modes

    func toggleGameMode() {
        releaseEverything()
        mode = mode == .game ? .touch : (profile == nil ? .touch : .game)
    }

    func toggleEditor() {
        releaseEverything()
        if mode == .edit {
            mode = profile?.isPlayable == true ? .game : .touch
            selectedControlID = nil
            waitingForKey = nil
        } else {
            mode = .edit
        }
    }

    func press(_ key: AndroidKeycode) {
        send([.injectKeycode(action: .down, keycode: key), .injectKeycode(action: .up, keycode: key)])
    }

    func rotate() { send(.rotateDevice) }

    func releaseEverything() {
        if var e = engine { send(e.releaseAll()); engine = e }
        if var t = touch { send(t.cancel()); touch = t }
        send(heldKeys.releaseAll())
        isAiming = false
    }

    // MARK: - Entrées (appelées par la vue vidéo)

    func keyEvent(_ key: KeyID, down: Bool, text: String?, modifiers: NSEvent.ModifierFlags) {
        if mode == .edit {
            if down { captureKey(key) }
            return
        }
        if mode == .game, var e = engine, e.handles(key) {
            send(e.handle(down ? .keyDown(key) : .keyUp(key), now: CACurrentMediaTime()))
            engine = e
            isAiming = e.isAiming
            return
        }
        if mode == .game, profile?.sendKeysToGame == true {
            send(TouchModeTranslator.gameKey(key, down: down, modifiers: Self.meta(modifiers),
                                             layoutCharacter: KeyboardLayout.character(for: key)))
            return
        }
        send(TouchModeTranslator.key(key, down: down, text: text, modifiers: Self.meta(modifiers)))
    }

    func mouseButton(_ button: TouchModeTranslator.Button, down: Bool, at p: CGPoint) {
        if mode == .edit { return }
        if mode == .game, var e = engine {
            let key: KeyID = button == .primary ? .mouseLeft : button == .secondary ? .mouseRight : .mouseMiddle
            if e.handles(key) {
                send(e.handle(down ? .keyDown(key) : .keyUp(key), now: CACurrentMediaTime()))
                engine = e
                return
            }
            if isAiming { return } // en visée, un clic non mappé ne doit pas toucher l'écran
        }
        guard var t = touch else { return }
        let v = Vec2(x: Double(p.x), y: Double(p.y))
        send(down ? t.mouseDown(button, at: v) : t.mouseUp(button, at: v))
        touch = t
    }

    func mouseDragged(to p: CGPoint) {
        guard mode != .edit, !isAiming, var t = touch else { return }
        send(t.mouseDragged(to: Vec2(x: Double(p.x), y: Double(p.y))))
        touch = t
    }

    func mouseMoved(delta: CGVector) {
        guard mode == .game, isAiming, var e = engine else { return }
        send(e.handle(.mouseDelta(Vec2(x: Double(delta.dx), y: Double(delta.dy))), now: CACurrentMediaTime()))
        engine = e
    }

    func scroll(at p: CGPoint, dx: CGFloat, dy: CGFloat) {
        guard mode != .edit, let t = touch else { return }
        send(t.scroll(at: Vec2(x: Double(p.x), y: Double(p.y)), dx: Double(dx), dy: Double(dy)))
    }

    func windowLostFocus() { releaseEverything() }

    private func tick() {
        guard var e = engine, e.hasActiveTouches else { return }
        send(e.tick(now: CACurrentMediaTime()))
        engine = e
    }

    private func send(_ messages: [ControlMessage]) {
        guard !messages.isEmpty else { return }
        heldKeys.observe(messages)
        session?.send(messages)
    }

    private func send(_ message: ControlMessage) { send([message]) }

    static func meta(_ f: NSEvent.ModifierFlags) -> AndroidMetaState {
        var m: AndroidMetaState = []
        if f.contains(.shift) { m.insert(.shiftOn) }
        if f.contains(.option) { m.insert(.altOn) }
        if f.contains(.control) { m.insert(.ctrlOn) }
        return m
    }

    // MARK: - Édition du profil

    func addControl(_ kind: ControlKind, label: String) {
        guard var p = profile else { return }
        let c = GameControl(kind: kind, label: label)
        p.controls.append(c)
        commit(p)
        selectedControlID = c.id
        switch kind {
        case .joystick: waitingForKey = nil
        case .aim: waitingForKey = p.aimToggleKey == nil ? .aimToggle : nil
        default: waitingForKey = .single(c.id)
        }
    }

    func removeSelected() {
        guard var p = profile, let id = selectedControlID else { return }
        p.controls.removeAll { $0.id == id }
        commit(p)
        selectedControlID = nil
        waitingForKey = nil
    }

    func move(_ id: UUID, to point: NormalizedPoint) {
        guard var p = profile, let i = p.controls.firstIndex(where: { $0.id == id }) else { return }
        let pt = point.clamped
        switch p.controls[i].kind {
        case let .tap(key, _): p.controls[i].kind = .tap(key: key, at: pt)
        case let .joystick(u, d, l, r, _, radius): p.controls[i].kind = .joystick(up: u, down: d, left: l, right: r, center: pt, radius: radius)
        case let .swipe(key, from, to, ms):
            let delta = Vec2(x: pt.x - from.x, y: pt.y - from.y)
            p.controls[i].kind = .swipe(key: key, from: pt, to: to.offset(by: delta).clamped, durationMs: ms)
        case let .aim(_, s): p.controls[i].kind = .aim(center: pt, sensitivity: s)
        }
        commit(p)
    }

    func updateSelected(_ transform: (inout GameControl) -> Void) {
        guard var p = profile, let id = selectedControlID, let i = p.controls.firstIndex(where: { $0.id == id }) else { return }
        transform(&p.controls[i])
        commit(p)
    }

    func rename(_ name: String) {
        guard var p = profile else { return }
        p.name = name
        commit(p)
    }

    private func captureKey(_ key: KeyID) {
        guard let capture = waitingForKey, var p = profile else { return }
        switch capture {
        case .aimToggle:
            p.aimToggleKey = key
        case let .single(id):
            guard let i = p.controls.firstIndex(where: { $0.id == id }) else { break }
            switch p.controls[i].kind {
            case let .tap(_, at): p.controls[i].kind = .tap(key: key, at: at)
            case let .swipe(_, f, t, ms): p.controls[i].kind = .swipe(key: key, from: f, to: t, durationMs: ms)
            default: break
            }
        case let .joystick(id, slot):
            guard let i = p.controls.firstIndex(where: { $0.id == id }),
                  case let .joystick(u, d, l, r, c, rad) = p.controls[i].kind else { break }
            var keys = [u, d, l, r]
            keys[slot] = key
            p.controls[i].kind = .joystick(up: keys[0], down: keys[1], left: keys[2], right: keys[3], center: c, radius: rad)
        }
        commit(p)
        waitingForKey = nil
    }

    /// Clic de souris pendant l'attente d'une touche : on peut assigner un bouton de souris.
    func captureMouse(_ button: TouchModeTranslator.Button) {
        captureKey(button == .primary ? .mouseLeft : button == .secondary ? .mouseRight : .mouseMiddle)
    }

    private func commit(_ p: GameProfile) {
        profile = p
        if var e = engine { send(e.setProfile(p)); engine = e }
        onProfileEdited?(p)
    }
}
