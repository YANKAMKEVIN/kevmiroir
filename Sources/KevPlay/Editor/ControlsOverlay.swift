import MiroirMac
import MiroirCore
import SwiftUI

/// Pastilles des touches posées sur l'image du jeu. Déplaçables en mode édition.
struct ControlsOverlay: View {
    let profile: GameProfile
    let letterbox: Letterbox
    @ObservedObject var controller: MirrorController

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(profile.controls) { control in
                ControlBadge(control: control, letterbox: letterbox,
                             selected: controller.selectedControlID == control.id,
                             editing: controller.mode == .edit,
                             waiting: controller.waitingForKey,
                             aimKey: profile.aimToggleKey)
                    .position(point(control.kind.anchor))
                    .gesture(drag(control))
                    .onTapGesture { controller.selectedControlID = control.id }
            }
        }
        .opacity(controller.mode == .edit ? 1 : 0.55)
    }

    private func point(_ n: NormalizedPoint) -> CGPoint {
        let v = letterbox.viewPoint(for: n)
        return CGPoint(x: v.x, y: v.y)
    }

    private func drag(_ control: GameControl) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .local)
            .onChanged { g in
                guard controller.mode == .edit else { return }
                controller.selectedControlID = control.id
                controller.move(control.id, to: letterbox.normalizedClamped(fromView: Vec2(x: g.location.x, y: g.location.y)))
            }
    }
}

private struct ControlBadge: View {
    let control: GameControl
    let letterbox: Letterbox
    let selected: Bool
    let editing: Bool
    let waiting: MirrorController.KeyCapture?
    let aimKey: KeyID?

    var body: some View {
        switch control.kind {
        case let .tap(key, _):
            pill(waitingFor(.single(control.id)) ? "?" : KeyboardLayout.label(key), icon: key.isMouse ? "computermouse.fill" : nil)
        case let .swipe(key, from, to, _):
            pill(waitingFor(.single(control.id)) ? "?" : KeyboardLayout.label(key), icon: "hand.draw.fill")
                .overlay(alignment: .center) {
                    let dx = (to.x - from.x) * letterbox.content.width, dy = (to.y - from.y) * letterbox.content.height
                    Image(systemName: "arrow.right").font(.system(size: 11, weight: .black)).foregroundStyle(Theme.cyan)
                        .rotationEffect(.radians(atan2(dy, dx))).offset(x: 26 * cos(atan2(dy, dx)), y: 26 * sin(atan2(dy, dx)))
                }
        case let .joystick(u, d, l, r, _, radius):
            let size = radius * letterbox.content.height * 2
            ZStack {
                Circle().fill(Color.black.opacity(0.25)).overlay(Circle().strokeBorder(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.6)), lineWidth: selected ? 2.5 : 1.5))
                key(u, slot: 0).offset(y: -size / 2)
                key(d, slot: 1).offset(y: size / 2)
                key(l, slot: 2).offset(x: -size / 2)
                key(r, slot: 3).offset(x: size / 2)
                Image(systemName: "arrow.up.and.down.and.arrow.left.and.right").font(.system(size: 14, weight: .bold)).foregroundStyle(.white.opacity(0.8))
            }
            .frame(width: size, height: size)
        case .aim:
            ZStack {
                Circle().strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])).foregroundStyle(selected ? Theme.coral : .white.opacity(0.7))
                    .frame(width: 64, height: 64)
                Image(systemName: "scope").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                Text(waiting == .aimToggle ? "?" : (aimKey.map(KeyboardLayout.label) ?? "—"))
                    .font(Theme.mono(10)).padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Capsule().fill(Theme.violet)).offset(y: 40)
            }
        }
    }

    private func waitingFor(_ c: MirrorController.KeyCapture) -> Bool { waiting == c }

    private func key(_ k: KeyID, slot: Int) -> some View {
        Text(waitingFor(.joystick(control.id, slot: slot)) ? "?" : KeyboardLayout.label(k))
            .font(Theme.mono(11)).foregroundStyle(.white)
            .frame(minWidth: 22, minHeight: 22)
            .background(Circle().fill(Theme.surfaceHigh.opacity(0.95)))
            .overlay(Circle().strokeBorder(Theme.stroke))
    }

    private func pill(_ text: String, icon: String?) -> some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).font(.system(size: 10, weight: .bold)) }
            Text(text).font(Theme.mono(12))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 9).frame(minWidth: 36, minHeight: 36)
        .background(Circle().fill(Color.black.opacity(0.45)).blur(radius: 0.5))
        .background(Capsule().fill(Theme.surfaceHigh.opacity(0.85)))
        .overlay(Capsule().strokeBorder(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.55)), lineWidth: selected ? 2.5 : 1.2))
        .shadow(color: selected ? Theme.coral.opacity(0.6) : .black.opacity(0.4), radius: selected ? 10 : 4)
        .scaleEffect(selected && editing ? 1.08 : 1)
    }
}
