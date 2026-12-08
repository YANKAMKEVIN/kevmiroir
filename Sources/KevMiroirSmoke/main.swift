import AppKit
import QuartzCore
import Foundation
import MiroirCore
import MiroirMac

/// Parcours complet automatisé : connexion → image → toucher → clavier → rotation → arrêt.
/// Par défaut le parcours ne touche à rien sur le téléphone (lecture de l'image et du son seulement) ;
/// --intrusive ajoute toucher, Accueil et rotation (émulateur uniquement).
/// Usage : swift run KevMiroirSmoke --serial emulator-5554 --intrusive [--seconds 6] [--preset balanced|competition|quality] [--no-audio]
///         [--reaction 10 --reaction-key Escape]  (ouvre/ferme un menu et mesure le temps de réaction)
///         [--start-app dev.kevin.kanto2026 --app-wait 12 --keys KeyW:800,KeyD:800,KeyE:150 --out dossier]
/// Sortie : rapport JSON sur stdout, code 0 si tout est bon.

struct Report: Encodable {
    var serial = ""
    var deviceName = ""
    var preset = ""
    var videoSize = ""
    var secondsToFirstFrame: Double?
    var framesDisplayed = 0
    var framesDropped = 0
    var averageFPS = 0.0
    var audioActive = false
    var audioFallback = false
    var layerFailed = false
    var rotationObserved = false
    var appStarted: String?
    var keysSent: [String] = []
    var screenshots: [String] = []
    var reactionSamplesMs: [Int] = []
    var reactionMedianMs: Int?
    var reactionP90Ms: Int?
    var error: String?
    var passed = false
}

func argument(_ name: String) -> String? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
    return a[i + 1]
}

@MainActor
func run() async -> Report {
    var report = Report()
    do {
        let adb = try ADBClient.locate()
        let devices = try await adb.devices()
        guard let device = devices.first(where: { $0.serial == argument("--serial") }) ?? devices.first(where: \.isReady) else {
            report.error = "Aucun appareil prêt"
            return report
        }
        report.serial = device.serial
        let preset = QualityPreset(rawValue: argument("--preset") ?? "balanced") ?? .balanced
        report.preset = preset.rawValue
        var settings = preset.settings
        if CommandLine.arguments.contains("--no-audio") { settings.audio = false }
        let seconds = Double(argument("--seconds") ?? "6") ?? 6

        let session = MirrorSession(adb: adb)
        let start = Date()
        Task { await session.start(device: device, settings: settings) }

        // Attente de la première image.
        while session.renderer.framesDisplayed == 0 {
            if case let .failed(msg) = session.phase { report.error = msg; return report }
            if Date().timeIntervalSince(start) > 60 { report.error = "Aucune image après 60 s"; session.stop(); return report }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        report.secondsToFirstFrame = Date().timeIntervalSince(start)
        report.deviceName = session.deviceName
        // La taille arrive par le fil vidéo puis passe sur le MainActor : elle peut suivre la
        // première image de quelques millisecondes.
        let sizeDeadline = Date().addingTimeInterval(3)
        while session.videoSize == nil, Date() < sizeDeadline { try await Task.sleep(nanoseconds: 20_000_000) }
        guard let size = session.videoSize else { report.error = "Taille vidéo inconnue"; session.stop(); return report }
        report.videoSize = size.description

        // Actions qui modifient l'écran du téléphone (toucher, Accueil, rotation) : seulement avec
        // --intrusive, pour ne jamais déranger une partie en cours sur un vrai téléphone.
        let intrusive = CommandLine.arguments.contains("--intrusive")
        let center = DevicePosition(point: IntPoint(x: size.width / 2, y: size.height / 2), frameSize: size)
        if intrusive { session.send([.injectTouch(action: .down, pointerID: PointerID.genericFinger, position: center, pressure: 1),
                      .injectTouch(action: .up, pointerID: PointerID.genericFinger, position: center, pressure: 0),
                      .injectKeycode(action: .down, keycode: .home), .injectKeycode(action: .up, keycode: .home)]) }

        // Option : lancer un jeu puis lui envoyer de vraies touches (ex. Pokemake).
        // --keys marche aussi sans --start-app : les touches vont à l'appli déjà au premier plan.
        let startApp = argument("--start-app")
        if startApp != nil || argument("--keys") != nil {
            if let pkg = startApp {
                session.send(.startApp(name: pkg))
                report.appStarted = pkg
                try await Task.sleep(nanoseconds: UInt64((Double(argument("--app-wait") ?? "12") ?? 12) * 1e9))
            }
            try await screencap(adb, device.serial, "avant-touches", &report)
            for item in (argument("--keys") ?? "").split(separator: ",") {
                let parts = item.split(separator: ":")
                let key = KeyID(String(parts[0]))
                let ms = parts.count > 1 ? (UInt64(parts[1]) ?? 150) : 150
                let down = TouchModeTranslator.gameKey(key, down: true, modifiers: [])
                guard !down.isEmpty else {
                    FileHandle.standardError.write(Data("touche inconnue ignorée : \(key.rawValue)\n".utf8))
                    continue
                }
                session.send(down)
                try await Task.sleep(nanoseconds: ms * 1_000_000)
                session.send(TouchModeTranslator.gameKey(key, down: false, modifiers: []))
                try await Task.sleep(nanoseconds: 250_000_000)
                report.keysSent.append("\(key.rawValue):\(ms)")
            }
            try await screencap(adb, device.serial, "apres-touches", &report)
        }

        // Option : temps de réaction. On ouvre/ferme N fois un menu avec une vraie touche (Échap par défaut)
        // et on mesure l'arrivée de l'image modifiée.
        if let n = argument("--reaction").flatMap(Int.init), n > 0 {
            let key = KeyID(argument("--reaction-key") ?? "Escape")
            final class Box: @unchecked Sendable {
                var probe = ReactionProbe(); var got: Double?; let lock = NSLock()
                func withLock<T>(_ body: (Box) -> T) -> T { lock.lock(); defer { lock.unlock() }; return body(self) }
            }
            let box = Box()
            session.renderer.onPacket = { bytes, t in
                box.withLock { b in if let d = b.probe.frame(bytes: bytes, at: t) { b.got = d } }
            }
            try await Task.sleep(nanoseconds: 1_500_000_000)
            for _ in 0..<(n * 2) {
                let armedAt = CACurrentMediaTime()
                box.withLock { b in b.got = nil; b.probe.arm(at: armedAt) }
                session.send(TouchModeTranslator.gameKey(key, down: true, modifiers: []))
                try await Task.sleep(nanoseconds: 60_000_000)
                session.send(TouchModeTranslator.gameKey(key, down: false, modifiers: []))
                try await Task.sleep(nanoseconds: 1_400_000_000)
                let d = box.withLock { $0.got }
                if let d { report.reactionSamplesMs.append(Int((d * 1000).rounded())) }
            }
            session.renderer.onPacket = nil
            if let s = ReactionProbe.summary(report.reactionSamplesMs.map(Double.init)) {
                report.reactionMedianMs = Int(s.median); report.reactionP90Ms = Int(s.p90)
            }
        }

        let measureStart = Date()
        let framesAtStart = session.renderer.framesDisplayed
        try await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
        let elapsed = Date().timeIntervalSince(measureStart)

        // Rotation : la taille doit s'inverser (ou au moins changer) puis on revient.
        if intrusive { session.send(.rotateDevice) }
        let rotStart = Date()
        while intrusive, Date().timeIntervalSince(rotStart) < 5 {
            if let s = session.videoSize, s != size { report.rotationObserved = true; break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        if report.rotationObserved { session.send(.rotateDevice); try await Task.sleep(nanoseconds: 1_500_000_000) }

        report.framesDisplayed = session.renderer.framesDisplayed
        report.framesDropped = session.renderer.framesDropped
        report.averageFPS = Double(report.framesDisplayed - framesAtStart) / elapsed
        report.audioActive = session.audioActive
        report.audioFallback = session.audioUnavailable
        report.layerFailed = session.renderer.layer.status == .failed
        if case let .failed(msg) = session.phase { report.error = msg }
        session.stop()
        report.passed = report.error == nil && report.framesDisplayed > 0 && !report.layerFailed
    } catch {
        report.error = (error as? LocalizedError)?.errorDescription ?? "\(error)"
    }
    return report
}

/// Capture l'écran du téléphone (preuve visuelle du parcours) dans le dossier `--out` (par défaut /tmp).
@MainActor
func screencap(_ adb: ADBClient, _ serial: String, _ name: String, _ report: inout Report) async throws {
    let dir = argument("--out") ?? NSTemporaryDirectory()
    let remote = "/data/local/tmp/kevmiroir-\(name).png"
    try await adb.run(["shell", "screencap", "-p", remote], serial: serial)
    let local = (dir as NSString).appendingPathComponent("\(name).png")
    try await adb.run(["pull", remote, local], serial: serial)
    _ = try? await adb.run(["shell", "rm", remote], serial: serial)
    report.screenshots.append(local)
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
Task { @MainActor in
    let report = await run()
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    print(String(decoding: try! enc.encode(report), as: UTF8.self))
    exit(report.passed ? 0 : 1)
}
app.run()
