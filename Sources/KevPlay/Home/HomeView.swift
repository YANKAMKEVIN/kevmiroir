import MiroirCore
import MiroirMac
import SwiftUI

/// Accueil : choisir le téléphone, la qualité et le profil de jeu, puis « Jouer ».
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            Theme.backdrop.ignoresSafeArea()
            Theme.backdrop2.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header
                    if let notice = model.storeNotice { NoticeBanner(text: notice) { model.dismissStoreNotice() } }
                    section("Téléphone", icon: "iphone.gen3") { DevicesSection() }
                    section("Qualité de l'image", icon: "sparkles.tv") { PresetSection() }
                    section("Profil de touches", icon: "keyboard") { ProfilesSection() }
                    footer
                }
                .padding(.horizontal, 40)
                .padding(.top, 34)
                .padding(.bottom, 40)
                .frame(maxWidth: 980)
                .frame(maxWidth: .infinity)
            }
        }
        .foregroundStyle(Theme.textPrimary)
        .onReceive(model.$devices) { devices in autoplayIfRequested(devices: devices) }
    }

    /// `KEVPLAY_AUTOPLAY=<série>` (ou l'ancien `KEVMIROIR_AUTOPLAY`) : lance directement la partie.
    /// `devices` vient de l'éditeur `@Published`, émis *avant* l'affectation : `model.devices` est encore
    /// l'ancienne liste à ce moment-là, d'où le paramètre. La partie est lancée au tour suivant de la boucle
    /// principale, quand le modèle est à jour.
    private func autoplayIfRequested(devices: [ADBDevice]) {
        guard let serial = (ProcessInfo.processInfo.environment["KEVPLAY_AUTOPLAY"] ?? ProcessInfo.processInfo.environment["KEVMIROIR_AUTOPLAY"]), model.session == nil,
              devices.contains(where: { $0.serial == serial && $0.isReady }) else { return }
        DispatchQueue.main.async {
            guard model.session == nil else { return }
            model.selectedSerial = serial
            model.play(openWindow: openWindow)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            LogoMark(size: 54)
            VStack(alignment: .leading, spacing: 4) {
                Text("KevPlay").font(Theme.title(32))
                Text("Tes jeux Android, sur le grand écran du Mac.").font(Theme.body(14)).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Button { model.play(openWindow: openWindow) } label: {
                Label("Jouer", systemImage: "play.fill")
            }
            .buttonStyle(GlowButtonStyle(enabled: model.selectedDevice != nil))
            .disabled(model.selectedDevice == nil)
            .keyboardShortcut(.return, modifiers: [.command])
        }
    }

    private var footer: some View {
        HStack(spacing: 18) {
            shortcut("⌘↩", "Jouer")
            shortcut("⌘F", "Plein écran")
            shortcut("⌘G", "Mode jeu ↔ tactile")
            shortcut("⌘E", "Placer les touches")
            shortcut("Clic droit", "Retour")
            Spacer()
        }
        .font(Theme.body(11))
        .foregroundStyle(Theme.textTertiary)
    }

    private func shortcut(_ k: String, _ label: String) -> some View {
        HStack(spacing: 6) {
            Text(k).font(Theme.mono(10)).padding(.horizontal, 6).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.07)))
            Text(label)
        }
    }

    private func section<C: View>(_ title: String, icon: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title.uppercased(), systemImage: icon).font(Theme.mono(11)).foregroundStyle(Theme.textTertiary)
            content()
        }
    }
}

private struct NoticeBanner: View {
    let text: String
    let dismiss: () -> Void
    var body: some View {
        HStack {
            Image(systemName: "info.circle.fill").foregroundStyle(Theme.warning)
            Text(text).font(Theme.body(12))
            Spacer()
            Button("OK", action: dismiss).buttonStyle(ChipButtonStyle())
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.warning.opacity(0.12)))
    }
}

private struct DevicesSection: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let problem = model.adbProblem {
            Card { SetupSteps(problem: problem) }
        } else if model.devices.isEmpty {
            Card { SetupSteps(problem: nil) }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 14)], spacing: 14) {
                ForEach(model.devices) { d in
                    DeviceCard(device: d, selected: d.serial == model.selectedDevice?.serial)
                        .onTapGesture { if d.isReady { model.selectedSerial = d.serial } }
                }
            }
        }
    }
}

private struct DeviceCard: View {
    let device: ADBDevice
    let selected: Bool

    var body: some View {
        Card(highlighted: selected) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)).frame(width: 46, height: 46)
                    Image(systemName: icon).font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.textSecondary))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(device.displayName).font(Theme.body(15, weight: .bold))
                    HStack(spacing: 6) {
                        Circle().fill(statusColor).frame(width: 7, height: 7)
                        Text(status).font(Theme.body(12)).foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer()
                if selected { Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(Theme.accent) }
            }
        }
        .contentShape(Rectangle())
        .opacity(device.isReady ? 1 : 0.75)
    }

    private var icon: String {
        switch device.transport {
        case .usb: return "cable.connector"
        case .wifi: return "wifi"
        case .emulator: return "desktopcomputer"
        }
    }

    private var status: String {
        switch device.state {
        case .device:
            switch device.transport {
            case .usb: return "Branché en USB · prêt"
            case .wifi: return "Sans fil · prêt"
            case .emulator: return "Émulateur · prêt"
            }
        case .unauthorized: return "Accepte l'autorisation sur le téléphone"
        case .offline: return "Hors ligne : rebranche le câble"
        case .noPermissions: return "Permission USB refusée"
        case .other: return "État inconnu"
        }
    }

    private var statusColor: Color { device.isReady ? Theme.success : Theme.warning }
}

private struct SetupSteps: View {
    let problem: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small).tint(Theme.coral)
                Text(problem == nil ? "En attente d'un téléphone…" : "Il manque un outil").font(Theme.body(15, weight: .bold))
            }
            if let problem { Text(problem).font(Theme.body(12)).foregroundStyle(Theme.warning) }
            step(1, "Sur le téléphone : Paramètres › À propos du téléphone › Informations sur le logiciel, touche 7 fois « Numéro de version ».")
            step(2, "Paramètres › Options de développement › active « Débogage USB ».")
            step(3, "Branche le câble USB et touche « Autoriser » sur le téléphone. Il apparaît ici tout seul.")
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)").font(Theme.mono(11)).frame(width: 22, height: 22).background(Circle().fill(Theme.accent))
            Text(text).font(Theme.body(13)).foregroundStyle(Theme.textSecondary)
        }
    }
}

private struct PresetSection: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                ForEach(QualityPreset.allCases) { p in
                    Card(highlighted: model.library.preset == p) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: icon(p)).foregroundStyle(model.library.preset == p ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.textSecondary))
                                Text(p.title).font(Theme.body(14, weight: .bold))
                            }
                            Text(p.subtitle).font(Theme.body(11)).foregroundStyle(Theme.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { model.select(preset: p) }
                }
            }
            HStack(spacing: 22) {
                Toggle("Son du téléphone sur le Mac", isOn: $model.library.settings.audio)
                Toggle("Éteindre l'écran du téléphone pendant la partie", isOn: $model.library.settings.turnScreenOff)
            }
            .toggleStyle(.switch).tint(Theme.coral).font(Theme.body(12)).foregroundStyle(Theme.textSecondary)
        }
    }

    private func icon(_ p: QualityPreset) -> String {
        switch p {
        case .competition: return "bolt.fill"
        case .balanced: return "dial.medium.fill"
        case .quality: return "sparkles"
        }
    }
}

private struct ProfilesSection: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
            Card(highlighted: model.library.activeProfileID == nil) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Sans mapping", systemImage: "hand.point.up.left.fill").font(Theme.body(14, weight: .bold))
                    Text("La souris est ton doigt, le clavier écrit.").font(Theme.body(11)).foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            }
            .contentShape(Rectangle())
            .onTapGesture { model.selectProfile(nil) }

            ForEach(model.library.profiles) { p in
                Card(highlighted: model.library.activeProfileID == p.id) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(p.name, systemImage: "gamecontroller.fill").font(Theme.body(14, weight: .bold)).lineLimit(1)
                        Text(summary(p)).font(Theme.body(11)).foregroundStyle(Theme.textSecondary).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                }
                .contentShape(Rectangle())
                .onTapGesture { model.selectProfile(p.id) }
                .contextMenu {
                    Button("Dupliquer") { model.duplicateProfile(p) }
                    Button("Supprimer", role: .destructive) { model.deleteProfile(p) }
                }
            }

            Button { model.newProfile() } label: {
                VStack(spacing: 6) {
                    Image(systemName: "plus").font(.system(size: 18, weight: .bold))
                    Text("Nouveau profil").font(Theme.body(12, weight: .semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 86)
                .foregroundStyle(Theme.textSecondary)
                .background(RoundedRectangle(cornerRadius: 18).strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [6, 5])).foregroundStyle(Theme.stroke))
            }
            .buttonStyle(.plain)
        }
    }

    private func summary(_ p: GameProfile) -> String {
        if p.sendKeysToGame && p.controls.isEmpty { return "Ton clavier pilote le jeu directement · la souris touche l'écran." }
        if p.controls.isEmpty { return "Vide : lance la partie puis ⌘E pour placer tes touches." }
        let labels = p.controls.compactMap(\.label).prefix(4).joined(separator: " · ")
        return "\(p.controls.count) commandes · \(labels)"
    }
}
