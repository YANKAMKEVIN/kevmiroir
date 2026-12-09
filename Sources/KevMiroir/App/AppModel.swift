import AppKit
import Combine
import MiroirCore
import MiroirMac
import SwiftUI

/// État global : bibliothèque sauvegardée, téléphones détectés, session en cours.
@MainActor
final class AppModel: ObservableObject {
    @Published var library: Library
    @Published private(set) var devices: [ADBDevice] = []
    @Published var selectedSerial: String?
    @Published private(set) var adbProblem: String?
    @Published private(set) var storeNotice: String?
    @Published private(set) var session: MirrorSession?

    let controller = MirrorController()
    private let store = LibraryStore(url: LibraryStore.defaultURL())
    private var adb: ADBClient?
    private var refreshTask: Task<Void, Never>?
    private var saveWork: DispatchWorkItem?
    private var bag: Set<AnyCancellable> = []

    init() {
        var lib = Library()
        do {
            let (loaded, outcome) = try store.load()
            lib = loaded
            switch outcome {
            case .restoredFromBackup: storeNotice = "Ta sauvegarde était abîmée : la version précédente a été restaurée."
            case .resetAfterCorruption: storeNotice = "Ta sauvegarde était illisible : elle a été mise de côté et les profils par défaut rechargés."
            default: break
            }
        } catch LibraryStore.StoreError.newerVersion {
            storeNotice = "Cette sauvegarde vient d'une version plus récente de KevMiroir : elle n'a pas été modifiée."
        } catch {
            storeNotice = "Sauvegarde illisible : \(error.localizedDescription)"
        }
        // Un nouveau profil fourni s'ajoute à la liste sans changer le profil choisi, et il est
        // enregistré tout de suite (sinon il ne l'était qu'à la prochaine modification).
        let seeded = lib.addNewSeededProfiles()
        if lib.activeProfileID == nil { lib.activeProfileID = lib.profiles.first?.id }
        library = lib
        selectedSerial = lib.lastDeviceSerial
        controller.onProfileEdited = { [weak self] profile in self?.updateProfile(profile) }
        $library.dropFirst().sink { [weak self] _ in self?.scheduleSave() }.store(in: &bag)
        if seeded { scheduleSave() }
        startDeviceRefresh()
    }

    // MARK: - Téléphones

    var selectedDevice: ADBDevice? {
        devices.first { $0.serial == selectedSerial && $0.isReady } ?? devices.first(where: \.isReady)
    }

    func startDeviceRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshDevices()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    func refreshDevices() async {
        do {
            if adb == nil { adb = try ADBClient.locate() }
            guard let adb else { return }
            let list = try await adb.devices()
            if list != devices { devices = list }
            adbProblem = nil
            if selectedSerial == nil || !list.contains(where: { $0.serial == selectedSerial }) {
                selectedSerial = list.first(where: { $0.isReady && $0.transport == .usb })?.serial ?? list.first(where: \.isReady)?.serial
            }
        } catch {
            adbProblem = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    // MARK: - Session

    func play(openWindow: OpenWindowAction) {
        guard let device = selectedDevice, let adb else { return }
        session?.stop()
        let s = MirrorSession(adb: adb)
        s.onDeviceClipboard = { text in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
        session = s
        library.lastDeviceSerial = device.serial
        controller.attach(session: s, profile: library.activeProfile)
        openWindow(id: "mirror")
        let settings = library.settings
        Task { await s.start(device: device, settings: settings) }
    }

    func stopSession() {
        controller.detach()
        session?.stop()
        session = nil
        for w in NSApp.windows where w.identifier?.rawValue.contains("mirror") == true { w.close() }
    }

    // MARK: - Profils et réglages

    func select(preset: QualityPreset) {
        library.preset = preset
        let keepAudio = library.settings.audio
        library.settings = preset.settings
        library.settings.audio = keepAudio
    }

    func selectProfile(_ id: UUID?) {
        library.activeProfileID = id
        controller.setProfile(library.activeProfile)
    }

    func updateProfile(_ profile: GameProfile) {
        guard let i = library.profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        library.profiles[i] = profile
    }

    func newProfile() {
        let p = GameProfile(name: "Nouveau jeu \(library.profiles.count + 1)")
        library.profiles.append(p)
        selectProfile(p.id)
    }

    func duplicateProfile(_ p: GameProfile) {
        var copy = p
        copy.id = UUID()
        copy.name = p.name + " (copie)"
        copy.controls = p.controls.map { GameControl(kind: $0.kind, label: $0.label) }
        library.profiles.append(copy)
        selectProfile(copy.id)
    }

    func deleteProfile(_ p: GameProfile) {
        library.profiles.removeAll { $0.id == p.id }
        if library.activeProfileID == p.id { selectProfile(library.profiles.first?.id) }
    }

    func dismissStoreNotice() { storeNotice = nil }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            do { try self.store.save(self.library) } catch { self.storeNotice = "Impossible d'enregistrer : \(error.localizedDescription)" }
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
}
