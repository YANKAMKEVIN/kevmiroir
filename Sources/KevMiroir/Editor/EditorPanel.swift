import MiroirMac
import MiroirCore
import SwiftUI

/// Panneau latéral de l'éditeur de touches.
struct EditorPanel: View {
    @ObservedObject var controller: MirrorController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "keyboard").foregroundStyle(Theme.accent)
                Text("Éditeur de touches").font(Theme.body(15, weight: .bold))
                Spacer()
                Button("Terminé") { controller.toggleEditor() }.buttonStyle(ChipButtonStyle(active: true))
            }
            if let profile = controller.profile {
                TextField("Nom du profil", text: Binding(get: { profile.name }, set: { controller.rename($0) }))
                    .textFieldStyle(.plain).font(Theme.body(13, weight: .semibold))
                    .padding(8).background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))

                Text("AJOUTER").font(Theme.mono(10)).foregroundStyle(Theme.textTertiary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    add("Touche", "hand.tap.fill") { .tap(key: KeyID("KeyF"), at: NormalizedPoint(x: 0.5, y: 0.5)) }
                    add("Joystick", "dpad.fill") {
                        .joystick(up: KeyID("KeyW"), down: KeyID("KeyS"), left: KeyID("KeyA"), right: KeyID("KeyD"),
                                  center: NormalizedPoint(x: 0.18, y: 0.7), radius: 0.11)
                    }
                    add("Glissement", "hand.draw.fill") {
                        .swipe(key: KeyID("KeyV"), from: NormalizedPoint(x: 0.5, y: 0.6), to: NormalizedPoint(x: 0.5, y: 0.35), durationMs: 120)
                    }
                    add("Visée souris", "scope") { .aim(center: NormalizedPoint(x: 0.62, y: 0.45), sensitivity: 1) }
                        .disabled(profile.aimControl != nil)
                }

                if let id = controller.selectedControlID, let control = profile.controls.first(where: { $0.id == id }) {
                    Divider().overlay(Theme.stroke)
                    SelectedControlEditor(control: control, controller: controller)
                } else {
                    Text("Glisse les pastilles sur l'image pour les placer sur les boutons du jeu. Clique une pastille pour la modifier.")
                        .font(Theme.body(12)).foregroundStyle(Theme.textSecondary)
                }

                if !profile.conflictingKeys.isEmpty {
                    Label("Touche utilisée deux fois : \(profile.conflictingKeys.sorted().map(KeyboardLayout.label).joined(separator: ", "))",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(Theme.body(12, weight: .semibold)).foregroundStyle(Theme.warning)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(width: 270)
        .frame(maxHeight: 560)
        // Fond presque opaque : lisible sur n'importe quel écran de jeu, même clair.
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface.opacity(0.96)))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.stroke))
        .shadow(color: .black.opacity(0.5), radius: 20, y: 8)
    }

    private func add(_ title: String, _ icon: String, _ kind: @escaping () -> ControlKind) -> some View {
        Button { controller.addControl(kind(), label: title) } label: {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                Text(title).font(Theme.body(11, weight: .semibold))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
        }
        .buttonStyle(ChipButtonStyle())
    }
}

private struct SelectedControlEditor: View {
    let control: GameControl
    @ObservedObject var controller: MirrorController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(control.label ?? control.kind.displayName).font(Theme.body(13, weight: .bold))
                Spacer()
                Button(role: .destructive) { controller.removeSelected() } label: { Image(systemName: "trash") }
                    .buttonStyle(ChipButtonStyle())
            }
            TextField("Nom (ex. Tir, Saut…)", text: Binding(get: { control.label ?? "" },
                                                          set: { v in controller.updateSelected { $0.label = v.isEmpty ? nil : v } }))
                .textFieldStyle(.plain).font(Theme.body(12))
                .padding(7).background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
            switch control.kind {
            case let .tap(key, _), let .swipe(key, _, _, _):
                keyRow("Touche", key, capture: .single(control.id))
            case let .joystick(u, d, l, r, _, radius):
                keyRow("Haut", u, capture: .joystick(control.id, slot: 0))
                keyRow("Bas", d, capture: .joystick(control.id, slot: 1))
                keyRow("Gauche", l, capture: .joystick(control.id, slot: 2))
                keyRow("Droite", r, capture: .joystick(control.id, slot: 3))
                slider("Taille", value: radius, range: 0.04...0.25) { v in
                    controller.updateSelected {
                        if case let .joystick(u, d, l, r, c, _) = $0.kind { $0.kind = .joystick(up: u, down: d, left: l, right: r, center: c, radius: v) }
                    }
                }
            case let .aim(_, sensitivity):
                keyRow("Activer la visée", controller.profile?.aimToggleKey, capture: .aimToggle)
                slider("Sensibilité", value: sensitivity, range: 0.2...4) { v in
                    controller.updateSelected { if case let .aim(c, _) = $0.kind { $0.kind = .aim(center: c, sensitivity: v) } }
                }
            }
            if case let .swipe(_, _, _, ms) = control.kind {
                slider("Durée (ms)", value: Double(ms), range: 40...600) { v in
                    controller.updateSelected { if case let .swipe(k, f, t, _) = $0.kind { $0.kind = .swipe(key: k, from: f, to: t, durationMs: Int(v)) } }
                }
            }
        }
    }

    private func keyRow(_ title: String, _ key: KeyID?, capture: MirrorController.KeyCapture) -> some View {
        HStack {
            Text(title).font(Theme.body(12)).foregroundStyle(Theme.textSecondary)
            Spacer()
            Button {
                controller.waitingForKey = capture
            } label: {
                Text(controller.waitingForKey == capture ? "Appuie sur une touche…" : (key.map(KeyboardLayout.label) ?? "Choisir"))
                    .font(Theme.mono(11))
            }
            .buttonStyle(ChipButtonStyle(active: controller.waitingForKey == capture))
        }
    }

    private func slider(_ title: String, value: Double, range: ClosedRange<Double>, set: @escaping (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(Theme.body(12)).foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(value >= 10 ? String(Int(value)) : String(format: "%.2f", value)).font(Theme.mono(10)).foregroundStyle(Theme.textTertiary)
            }
            Slider(value: Binding(get: { value }, set: set), in: range).tint(Theme.coral)
        }
    }
}
