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
    private var modeSubscription: AnyCancellable?
    private weak var observedWindow: NSWindow?
    private var fullScreenKeyMonitor: Any?
    /// Fenêtre de jeu actuelle (pour ⌘F, quelle que soit la fenêtre au premier plan).
    static weak var current: SurfaceView?

    func followVideoSize(of controller: MirrorController) {
        sizeSubscription = controller.$videoSize
            .compactMap { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] size in self?.fitWindow(to: size) }
        // L'éditeur peut agrandir la fenêtre : à sa fermeture, on remet la fenêtre au format de l'image.
        modeSubscription = controller.$mode
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] mode in if mode != .edit { self?.snapToVideoAspect() } }
    }

    /// Plein écran de la fenêtre de jeu.
    static func toggleFullScreen() {
        guard let window = current?.window ?? NSApp.keyWindow else { return }
        allowFullScreen(window)
        window.toggleFullScreen(nil)
    }

    /// SwiftUI classe la fenêtre « Partie » comme auxiliaire (pas de plein écran) et peut remettre
    /// ce réglage : on le corrige à l'ouverture, à chaque prise de focus et juste avant de basculer.
    static func allowFullScreen(_ window: NSWindow) {
        var behavior = window.collectionBehavior
        behavior.remove([.fullScreenAuxiliary, .fullScreenNone, .auxiliary])
        behavior.insert([.fullScreenPrimary, .primary])
        if behavior != window.collectionBehavior { window.collectionBehavior = behavior }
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
        guard let window else { return }
        SurfaceView.current = self
        installFullScreenShortcut()
        window.makeFirstResponder(self)
        window.acceptsMouseMovedEvents = true
        // Sans ça, le bouton vert et ⌘F ne proposent pas le plein écran pour cette fenêtre.
        SurfaceView.allowFullScreen(window)
        if observedWindow !== window {
            let center = NotificationCenter.default
            if let old = observedWindow {
                center.removeObserver(self, name: NSWindow.didResignKeyNotification, object: old)
                center.removeObserver(self, name: NSWindow.didEndLiveResizeNotification, object: old)
                center.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: old)
                center.removeObserver(self, name: NSWindow.didExitFullScreenNotification, object: old)
                center.removeObserver(self, name: NSWindow.didEnterFullScreenNotification, object: old)
                center.removeObserver(self, name: NSWindow.didResizeNotification, object: old)
            }
            // SwiftUI réécrit le réglage à chaque recalcul des tailles min/max (entrée/sortie du plein
            // écran, redimensionnement) : on le corrige juste après lui.
            for name in [NSWindow.didExitFullScreenNotification, NSWindow.didEnterFullScreenNotification,
                         NSWindow.didResizeNotification] {
                center.addObserver(self, selector: #selector(reapplyFullScreenLater(_:)), name: name, object: window)
            }
            center.addObserver(self, selector: #selector(becameKey), name: NSWindow.didBecomeKeyNotification, object: window)
            center.addObserver(self, selector: #selector(lostFocus), name: NSWindow.didResignKeyNotification, object: window)
            center.addObserver(self, selector: #selector(liveResizeEnded), name: NSWindow.didEndLiveResizeNotification, object: window)
            observedWindow = window
        }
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
        var frame = NSRect(x: 0, y: 0, width: width.rounded(), height: height.rounded() + titleBarHeight(window))
        frame.origin = NSPoint(x: visible.midX - frame.width / 2, y: visible.midY - frame.height / 2)
        window.setFrame(frame, display: true, animate: true)
    }

    /// Hauteur de la barre de titre : l'image se place dessous, jamais derrière.
    private func titleBarHeight(_ window: NSWindow) -> CGFloat {
        max(0, window.frame.height - window.contentLayoutRect.height)
    }

    /// Après un redimensionnement à la main (ou la fermeture de l'éditeur), on ajuste la hauteur
    /// pour que l'image remplisse la fenêtre sans bandes noires, en gardant la largeur et le bord haut.
    func snapToVideoAspect() {
        guard let window, !window.styleMask.contains(.fullScreen), let size = fittedSize,
              size.width > 0, size.height > 0 else { return }
        let aspect = CGFloat(size.width) / CGFloat(size.height)
        var frame = window.frame
        var width = frame.width
        var videoHeight = (width / aspect).rounded()
        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame, videoHeight + titleBarHeight(window) > visible.height {
            videoHeight = visible.height - titleBarHeight(window)
            width = (videoHeight * aspect).rounded()
        }
        let height = videoHeight + titleBarHeight(window)
        guard abs(height - frame.height) > 1 || abs(width - frame.width) > 1 else { return }
        frame.origin.y += frame.height - height
        frame.size = NSSize(width: width, height: height)
        window.setFrame(frame, display: true, animate: true)
    }

    @objc private func liveResizeEnded() { snapToVideoAspect() }

    /// ⌘F traité ici, avant le menu : après une bascule par le bouton vert, une fenêtre de transition
    /// d'AppKit peut garder le raccourci et le menu ne le reçoit plus.
    private func installFullScreenShortcut() {
        guard fullScreenKeyMonitor == nil else { return }
        fullScreenKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, window.isVisible,
                  event.keyCode == 0x03, // touche F physique
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else { return event }
            // Seulement pour la fenêtre de jeu (ou une fenêtre de transition sans barre de titre).
            if let target = event.window, target !== window, target.styleMask.contains(.titled) { return event }
            SurfaceView.allowFullScreen(window)
            window.toggleFullScreen(nil)
            return nil
        }
    }

    override func removeFromSuperview() {
        if let monitor = fullScreenKeyMonitor { NSEvent.removeMonitor(monitor); fullScreenKeyMonitor = nil }
        super.removeFromSuperview()
    }

    @objc private func becameKey() { if let window { SurfaceView.allowFullScreen(window) } }

    @objc private func reapplyFullScreenLater(_ note: Notification) {
        let fullScreenChanged = note.name != NSWindow.didResizeNotification
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            SurfaceView.allowFullScreen(window)
            // Après une bascule par le bouton vert, le focus clavier peut quitter la vue :
            // les raccourcis (⌘F…) n'atteignent plus le menu. On le remet sur l'image.
            if fullScreenChanged {
                window.makeKeyAndOrderFront(nil)
                window.makeFirstResponder(self)
            }
        }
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
