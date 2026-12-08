import AppKit
import Combine
import MiroirCore
import MiroirMac
import SwiftUI

/// Vue AppKit qui affiche la vidéo et capte clavier/souris avec la latence la plus faible possible.
struct VideoSurface: NSViewRepresentable {
    let session: MirrorSession
    let controller: MirrorController

    func makeNSView(context: Context) -> SurfaceView {
        let v = SurfaceView()
        v.controller = controller
        v.attach(layer: session.renderer.layer)
        // SwiftUI ne rappelle pas `updateNSView` quand seules des propriétés publiées du contrôleur
        // changent (mêmes références) : la vue suit donc elle-même la taille vidéo.
        v.followVideoSize(of: controller)
        return v
    }

    func updateNSView(_ view: SurfaceView, context: Context) {
        view.controller = controller
        view.setAiming(controller.isAiming && controller.mode == .game)
        if let size = controller.videoSize { view.fitWindow(to: size) }
    }
}

final class SurfaceView: NSView {
    weak var controller: MirrorController?
    private var aiming = false
    private var tracking: NSTrackingArea?
    private var fittedSize: IntSize?
    private var pendingSize: IntSize?
    private var sizeSubscription: AnyCancellable?

    func followVideoSize(of controller: MirrorController) {
        sizeSubscription = controller.$videoSize
            .compactMap { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] size in self?.fitWindow(to: size) }
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func attach(layer video: CALayer) {
        wantsLayer = true
        layer?.backgroundColor = .black
        video.frame = bounds
        video.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer?.addSublayer(video)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
        window?.acceptsMouseMovedEvents = true
        NotificationCenter.default.addObserver(self, selector: #selector(lostFocus), name: NSWindow.didResignKeyNotification, object: window)
        controller?.viewResized(bounds.size)
        if let pendingSize { fitWindow(to: pendingSize) }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.sublayers?.forEach { $0.frame = bounds }
        CATransaction.commit()
        controller?.viewResized(newSize)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds, options: [.activeInKeyWindow, .mouseMoved, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    /// Donne à la fenêtre la forme de l'écran du téléphone (portrait ou paysage) : pas de bandes noires.
    func fitWindow(to size: IntSize) {
        guard size != fittedSize, size.width > 0, size.height > 0 else { return }
        guard let window else { pendingSize = size; return }
        guard !window.styleMask.contains(.fullScreen), let screen = window.screen ?? NSScreen.main else { return }
        pendingSize = nil
        fittedSize = size
        let aspect = CGFloat(size.width) / CGFloat(size.height)
        let visible = screen.visibleFrame
        let current = window.contentRect(forFrameRect: window.frame)
        // Portrait : presque toute la hauteur de l'écran. Paysage : on garde au moins la largeur actuelle.
        var height = aspect < 1 ? visible.height * 0.9 : min(max(current.width, visible.width * 0.7) / aspect, visible.height * 0.9)
        var width = height * aspect
        if width > visible.width * 0.9 { width = visible.width * 0.9; height = width / aspect }
        let content = NSRect(x: 0, y: 0, width: width.rounded(), height: height.rounded())
        var frame = window.frameRect(forContentRect: content)
        frame.origin = NSPoint(x: visible.midX - frame.width / 2, y: visible.midY - frame.height / 2)
        window.contentAspectRatio = NSSize(width: size.width, height: size.height)
        window.setFrame(frame, display: true, animate: true)
    }

    @objc private func lostFocus() {
        setAiming(false)
        controller?.windowLostFocus()
    }

    /// Visée : curseur caché et figé, seuls les déplacements relatifs comptent.
    func setAiming(_ on: Bool) {
        guard on != aiming else { return }
        aiming = on
        if on {
            NSCursor.hide()
            CGAssociateMouseAndMouseCursorPosition(0)
        } else {
            CGAssociateMouseAndMouseCursorPosition(1)
            NSCursor.unhide()
        }
    }

    // MARK: Clavier

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) { super.keyDown(with: event); return }
        guard let key = MacKeyCodes.keyID(forMacKeyCode: event.keyCode) else { return }
        controller?.keyEvent(key, down: true, text: event.characters, modifiers: event.modifierFlags)
    }

    override func keyUp(with event: NSEvent) {
        if event.modifierFlags.contains(.command) { return }
        guard let key = MacKeyCodes.keyID(forMacKeyCode: event.keyCode) else { return }
        controller?.keyEvent(key, down: false, text: event.characters, modifiers: event.modifierFlags)
    }

    override func flagsChanged(with event: NSEvent) {
        guard let key = MacKeyCodes.keyID(forMacKeyCode: event.keyCode) else { return }
        let flag: NSEvent.ModifierFlags
        switch key.rawValue {
        case "ShiftLeft", "ShiftRight": flag = .shift
        case "ControlLeft", "ControlRight": flag = .control
        case "AltLeft", "AltRight": flag = .option
        case "CapsLock": flag = .capsLock
        default: return
        }
        controller?.keyEvent(key, down: event.modifierFlags.contains(flag), text: nil, modifiers: event.modifierFlags)
    }

    // MARK: Souris

    private func point(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        if controller?.waitingForKey != nil { controller?.captureMouse(.primary); return }
        controller?.mouseButton(.primary, down: true, at: point(e))
    }
    override func mouseUp(with e: NSEvent) { controller?.mouseButton(.primary, down: false, at: point(e)) }
    override func rightMouseDown(with e: NSEvent) {
        if controller?.waitingForKey != nil { controller?.captureMouse(.secondary); return }
        controller?.mouseButton(.secondary, down: true, at: point(e))
    }
    override func rightMouseUp(with e: NSEvent) { controller?.mouseButton(.secondary, down: false, at: point(e)) }
    override func otherMouseDown(with e: NSEvent) {
        if controller?.waitingForKey != nil { controller?.captureMouse(.middle); return }
        controller?.mouseButton(.middle, down: true, at: point(e))
    }
    override func otherMouseUp(with e: NSEvent) { controller?.mouseButton(.middle, down: false, at: point(e)) }

    override func mouseDragged(with e: NSEvent) {
        if aiming { controller?.mouseMoved(delta: CGVector(dx: e.deltaX, dy: e.deltaY)) } else { controller?.mouseDragged(to: point(e)) }
    }
    override func rightMouseDragged(with e: NSEvent) { if aiming { controller?.mouseMoved(delta: CGVector(dx: e.deltaX, dy: e.deltaY)) } }
    override func mouseMoved(with e: NSEvent) { if aiming { controller?.mouseMoved(delta: CGVector(dx: e.deltaX, dy: e.deltaY)) } }

    override func scrollWheel(with e: NSEvent) {
        // Trackpad : deltas précis en points → on ramène à des « crans ».
        let k: CGFloat = e.hasPreciseScrollingDeltas ? 1.0 / 24 : 1
        controller?.scroll(at: point(e), dx: e.scrollingDeltaX * k, dy: e.scrollingDeltaY * k)
    }
}
