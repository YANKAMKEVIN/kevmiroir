import MiroirCore
import MiroirMac
import SwiftUI

/// Fenêtre de jeu : vidéo plein cadre, barre flottante, superposition des touches, éditeur.
struct MirrorScreen: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            if let session = model.session {
                SessionView(session: session, controller: model.controller)
            } else {
                Placeholder(title: "Aucune partie en cours", message: "Lance une partie depuis l'accueil.")
            }
        }
        // La vidéo reste sous la barre de titre (sinon le haut du jeu est caché) ; seul le fond noir la déborde.
        .background(Color.black.ignoresSafeArea())
        .onDisappear { model.stopSession() }
    }
}

private struct SessionView: View {
    @ObservedObject var session: MirrorSession
    @ObservedObject var controller: MirrorController
    @EnvironmentObject private var model: AppModel
    @State private var hudVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var hintVisible = true
    @State private var hintTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            VideoSurface(session: session, controller: controller)
            if controller.mode != .touch, let lb = controller.letterbox, let profile = controller.profile {
                ControlsOverlay(profile: profile, letterbox: lb, controller: controller)
                    .allowsHitTesting(controller.mode == .edit)
            }
            statusLayer
            VStack {
                if hudVisible { TopBar(session: session, controller: controller).transition(.move(edge: .top).combined(with: .opacity)) }
                Spacer()
                if controller.mode == .game && controller.showHelp && (hintVisible || controller.isAiming) { GameHint(controller: controller) }
            }
            .padding(12)
            if controller.mode == .edit {
                // Défilant : le panneau ne force jamais la fenêtre à grandir.
                HStack {
                    Spacer()
                    ScrollView(.vertical, showsIndicators: false) { EditorPanel(controller: controller).padding(12) }
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        // En mode jeu, la barre ne réapparaît pas au survol : elle masquerait le haut du jeu.
        // Elle reste accessible par ⌘G (mode tactile) et le menu « Partie ».
        .onContinuousHover { phase in
            if case let .active(p) = phase, p.y < 70, controller.mode != .game { showHUD() }
        }
        .onAppear { showHUD(); showHint() }
        .onChange(of: controller.mode) { mode in
            if mode == .game { hudVisible = false; hideTask?.cancel(); showHint() } else { showHUD() }
        }
        .animation(.easeOut(duration: 0.2), value: hudVisible)
        .animation(.easeOut(duration: 0.2), value: controller.mode)
        .animation(.easeOut(duration: 0.3), value: hintVisible)
    }

    @ViewBuilder private var statusLayer: some View {
        switch session.phase {
        case let .connecting(step):
            Placeholder(title: "Connexion à \(session.deviceName)…", message: step, spinner: true)
        case let .failed(message):
            Placeholder(title: "La partie s'est arrêtée", message: message, action: ("Réessayer", { model.stopSession() }))
        case .ended:
            Placeholder(title: "Partie terminée", message: "Tu peux fermer cette fenêtre.")
        case .running where session.videoSize == nil:
            Placeholder(title: "En attente de l'image…", message: "Déverrouille ton téléphone si l'écran est éteint.", spinner: true)
        default:
            EmptyView()
        }
    }

    /// Le rappel « Mode jeu » s'efface tout seul pour ne pas couvrir le bas du jeu.
    private func showHint() {
        hintVisible = true
        hintTask?.cancel()
        hintTask = Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !Task.isCancelled { hintVisible = false }
        }
    }

    private func showHUD() {
        hudVisible = true
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if !Task.isCancelled { hudVisible = false }
        }
    }
}

private struct TopBar: View {
    @ObservedObject var session: MirrorSession
    @ObservedObject var controller: MirrorController

    var body: some View {
        HStack(spacing: 8) {
            LogoMark(size: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.deviceName).font(Theme.body(12, weight: .bold))
                HStack(spacing: 6) {
                    Circle().fill(session.framesPerSecond > 0 ? Theme.success : Theme.warning).frame(width: 6, height: 6)
                    Text("\(session.framesPerSecond) i/s").font(Theme.mono(10)).foregroundStyle(Theme.textSecondary)
                    if let s = session.videoSize { Text(s.description).font(Theme.mono(10)).foregroundStyle(Theme.textTertiary) }
                    if session.audioActive { Image(systemName: "speaker.wave.2.fill").font(.system(size: 9)).foregroundStyle(Theme.textTertiary) }
                    if session.audioUnavailable {
                        Image(systemName: "speaker.slash.fill").font(.system(size: 9)).foregroundStyle(Theme.warning)
                            .help("Ce téléphone ne permet pas de capturer le son : partie lancée sans le son.")
                    }
                }
            }
            Divider().frame(height: 22).overlay(Theme.stroke)
            Button { controller.press(.back) } label: { Image(systemName: "chevron.backward") }.buttonStyle(ChipButtonStyle()).help("Retour (clic droit)")
            Button { controller.press(.home) } label: { Image(systemName: "circle") }.buttonStyle(ChipButtonStyle()).help("Accueil Android")
            Button { controller.press(.appSwitch) } label: { Image(systemName: "square.on.square") }.buttonStyle(ChipButtonStyle()).help("Applis récentes")
            Button { controller.rotate() } label: { Image(systemName: "rotate.right") }.buttonStyle(ChipButtonStyle()).help("Pivoter (⌥⌘R)")
            Divider().frame(height: 22).overlay(Theme.stroke)
            Button { controller.toggleGameMode() } label: {
                Label(controller.mode == .game ? "Mode jeu" : "Mode tactile", systemImage: controller.mode == .game ? "gamecontroller.fill" : "hand.point.up.left.fill")
            }
            .buttonStyle(ChipButtonStyle(active: controller.mode == .game))
            .disabled(controller.profile == nil)
            .help("Basculer mapping de touches / souris = doigt (⌘G)")
            Button { controller.toggleEditor() } label: { Label("Touches", systemImage: "keyboard") }
                .buttonStyle(ChipButtonStyle(active: controller.mode == .edit))
                .disabled(controller.profile == nil)
                .help("Placer les touches sur l'écran (⌘E)")
            Button { SurfaceView.toggleFullScreen() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                .buttonStyle(ChipButtonStyle()).help("Plein écran (⌘F)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.stroke))
        .shadow(color: .black.opacity(0.4), radius: 14, y: 4)
    }
}

private struct GameHint: View {
    @ObservedObject var controller: MirrorController
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "gamecontroller.fill").foregroundStyle(Theme.accent)
            Text(controller.isAiming ? "Visée active · \(controller.profile?.aimToggleKey.map(KeyboardLayout.label) ?? "") pour libérer"
                                     : "Mode jeu · ⌘G tactile · ⌘E touches")
                .font(Theme.body(12, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Button { controller.showHelp = false } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(Theme.textTertiary)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .transition(.opacity)
    }
}

struct Placeholder: View {
    var title: String
    var message: String
    var spinner = false
    var action: (String, () -> Void)?

    var body: some View {
        ZStack {
            Theme.background.opacity(0.92)
            Theme.backdrop
            VStack(spacing: 14) {
                if spinner { ProgressView().controlSize(.large).tint(Theme.coral) } else { LogoMark(size: 54) }
                Text(title).font(Theme.title(22)).multilineTextAlignment(.center)
                Text(message).font(Theme.body(13)).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center).frame(maxWidth: 460)
                if let action { Button(action.0, action: action.1).buttonStyle(GlowButtonStyle()).padding(.top, 6) }
            }
            .padding(30)
        }
    }
}
