import Foundation
import MiroirCore

/// Une session de recopie : démarre le serveur sur le téléphone, ouvre les flux
/// et distribue vidéo / son / messages.
@MainActor
public final class MirrorSession: ObservableObject {
    public enum Phase: Equatable {
        case idle
        case connecting(String)
        case running
        case failed(String)
        case ended
    }

    @Published public private(set) var phase: Phase = .idle
    @Published public private(set) var deviceName = ""
    @Published public private(set) var videoSize: IntSize?
    @Published public private(set) var framesPerSecond = 0
    @Published public private(set) var audioActive = false

    public let renderer = VideoRenderer(codec: .h264)
    public var onDeviceClipboard: ((String) -> Void)?
    public var onVideoSizeChange: ((IntSize) -> Void)?

    private let adb: ADBClient
    private var serverProcess: Process?
    private var sockets: [SocketRole: TCPStream] = [:]
    private var forwardPort: UInt16?
    private var serial: String?
    private var audioPlayer: AudioPlayer?
    private var frameCounter = 0
    private var fpsTimer: Timer?
    private var stopping = false
    private var serverLog = ""

    public init(adb: ADBClient) { self.adb = adb }

    /// Délai maximal entre le lancement du module et sa première réponse.
    nonisolated static let connectTimeout: TimeInterval = 30

    public static var bundledServerURL: URL? {
        Bundle.module.url(forResource: "kevmiroir-server", withExtension: "jar")
    }

    // MARK: - Démarrage

    /// Vrai si le son a dû être coupé parce que le téléphone ne sait pas le capturer.
    @Published public private(set) var audioUnavailable = false

    public func start(device: ADBDevice, settings: StreamSettings) async {
        guard phase != .running else { return }
        do {
            try await attempt(device: device, settings: settings)
        } catch {
            let detail = serverLog.split(separator: "\n").last(where: { $0.contains("ERROR") || $0.contains("Exception") }).map(String.init)
            if settings.audio, !stopping {
                // Certains appareils (émulateur sans son, vieux Android) font planter la capture audio :
                // on relance une fois sans le son plutôt que d'échouer.
                cleanUp()
                audioUnavailable = true
                var silent = settings
                silent.audio = false
                do { try await attempt(device: device, settings: silent); return } catch {
                    let d2 = serverLog.split(separator: "\n").last(where: { $0.contains("ERROR") || $0.contains("Exception") }).map(String.init)
                    fail((error as? LocalizedError)?.errorDescription ?? error.localizedDescription, detail: d2)
                    return
                }
            }
            fail((error as? LocalizedError)?.errorDescription ?? error.localizedDescription, detail: detail)
        }
    }

    private func attempt(device: ADBDevice, settings: StreamSettings) async throws {
        stopping = false
        serial = device.serial
        deviceName = device.displayName
        serverLog = ""
        do {
            guard let jar = Self.bundledServerURL else { throw SessionError.serverMissing }
            phase = .connecting("Envoi du module sur le téléphone…")
            try await adb.run(["push", jar.path, ServerCommand.devicePath], serial: device.serial, timeout: 30)

            let command = ServerCommand(scid: UInt32.random(in: 1...0x7FFF_FFFF), settings: settings)
            let port = TCPStream.freePort()
            phase = .connecting("Ouverture du tunnel USB…")
            try await adb.run(["forward", "tcp:\(port)", "localabstract:\(command.socketName)"], serial: device.serial)
            forwardPort = port

            phase = .connecting("Démarrage de la capture…")
            serverProcess = try adb.spawn(["shell"] + command.shellArguments, serial: device.serial,
                                          onOutput: { [weak self] line in Task { @MainActor in self?.serverLog += line } },
                                          onExit: { [weak self] status in Task { @MainActor in self?.serverExited(status) } })

            let alive = ProcessBox(serverProcess)
            let opened = try await Self.openSockets(port: port, roles: command.socketOrder, serverAlive: { alive.isRunning })
            sockets = opened.sockets
            if !opened.deviceName.isEmpty { deviceName = Self.friendlyName(opened.deviceName, fallback: device.displayName) }

            renderer.reset(codec: settings.videoCodec == .h265 ? .h265 : .h264)
            renderer.onFrame = { [weak self] in Task { @MainActor in self?.frameCounter += 1 } }
            startReaders(settings: settings)
            startFPSTimer()
            if settings.turnScreenOff { send(.setDisplayPower(on: false)) }
            phase = .running
        }
    }

    private struct OpenedSockets: @unchecked Sendable { var sockets: [SocketRole: TCPStream]; var deviceName: String }

    /// Le tunnel adb accepte la connexion avant que le serveur écoute : on attend l'octet « factice »
    /// envoyé par le serveur sur la première socket pour savoir que c'est vraiment branché.
    private nonisolated static func openSockets(port: UInt16, roles: [SocketRole],
                                                serverAlive: @escaping @Sendable () -> Bool) async throws -> OpenedSockets {
        try await Task.detached(priority: .userInitiated) {
            var first: TCPStream?
            // Le démarrage de la JVM Android (app_process) peut dépasser 15 s sur un appareil
            // d'entrée de gamme ou un émulateur chargé : on laisse 30 s avant d'abandonner.
            let deadline = Date().addingTimeInterval(Self.connectTimeout)
            while first == nil {
                if let s = try? TCPStream(port: port), let dummy = try? s.readExactly(1), dummy == [0] {
                    first = s
                } else if !serverAlive() {
                    throw SessionError.serverStopped
                } else if Date() > deadline {
                    throw SessionError.timeout
                } else {
                    try await Task.sleep(nanoseconds: 100_000_000)
                }
            }
            var sockets: [SocketRole: TCPStream] = [roles[0]: first!]
            for role in roles.dropFirst() { sockets[role] = try TCPStream(port: port) }
            let meta = try first!.readExactly(DeviceMeta.length)
            return OpenedSockets(sockets: sockets, deviceName: DeviceMeta.parseName(meta))
        }.value
    }

    private func startReaders(settings: StreamSettings) {
        if let video = sockets[.video] {
            let renderer = self.renderer
            Self.readLoop(video, name: "kevmiroir.video") { [weak self] events in
                for e in events {
                    if case let .session(size, _) = e {
                        Task { @MainActor in self?.updateVideoSize(size) }
                    } else if case .configurationError = e {
                        Task { @MainActor in self?.fail("Le téléphone refuse cette configuration vidéo. Essaie le préréglage « Équilibré ».") }
                    }
                    renderer.handle(e)
                }
            } onEnd: { [weak self] in Task { @MainActor in self?.streamEnded() } }
        }
        if let audio = sockets[.audio] {
            let player = AudioPlayer()
            do { try player.start(); audioPlayer = player } catch { audioPlayer = nil }
            Self.readLoop(audio, name: "kevmiroir.audio") { [weak self] events in
                for e in events {
                    if case .codec = e { Task { @MainActor in self?.audioActive = true } }
                    if case .disabled = e { Task { @MainActor in self?.audioActive = false } }
                    player.handle(e)
                }
            } onEnd: {}
        }
        if let control = sockets[.control] {
            let thread = Thread { [weak self] in
                var parser = DeviceMessageParser()
                while true {
                    let chunk = control.read()
                    if chunk.isEmpty { break }
                    guard let msgs = try? parser.feed(chunk) else { break }
                    for case let .clipboard(text) in msgs {
                        Task { @MainActor in self?.onDeviceClipboard?(text) }
                    }
                }
            }
            thread.name = "kevmiroir.control"
            thread.start()
        }
    }

    private nonisolated static func readLoop(_ socket: TCPStream, name: String,
                                             handle: @escaping @Sendable ([StreamEvent]) -> Void,
                                             onEnd: @escaping @Sendable () -> Void) {
        let thread = Thread {
            var demuxer = StreamDemuxer()
            while true {
                let chunk = socket.read()
                if chunk.isEmpty { break }
                guard let events = try? demuxer.feed(chunk) else { break }
                if !events.isEmpty { handle(events) }
            }
            onEnd()
        }
        thread.name = name
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    // MARK: - Contrôle

    /// Envoie un message au téléphone (thread-safe, non bloquant pour l'interface).
    public func send(_ message: ControlMessage) {
        guard let control = sockets[.control] else { return }
        let bytes = message.encode()
        Self.controlQueue.async { try? control.write(bytes) }
    }

    public func send(_ messages: [ControlMessage]) { messages.forEach(send) }

    private static let controlQueue = DispatchQueue(label: "kevmiroir.control.write", qos: .userInteractive)

    // MARK: - Fin

    public func stop() {
        guard !stopping else { return }
        stopping = true
        cleanUp()
        if case .failed = phase {} else { phase = .ended }
    }

    /// Libère sockets, processus et tunnel sans changer la phase (utilisé aussi avant une relance).
    private func cleanUp() {
        fpsTimer?.invalidate()
        audioPlayer?.stop()
        audioPlayer = nil
        sockets.values.forEach { $0.close() }
        sockets = [:]
        serverProcess?.terminate()
        serverProcess = nil
        if let port = forwardPort, let serial {
            let adb = self.adb
            Task.detached { try? await adb.run(["forward", "--remove", "tcp:\(port)"], serial: serial) }
        }
        forwardPort = nil
    }

    private func streamEnded() {
        guard !stopping else { return }
        fail("Le téléphone s'est déconnecté.")
    }

    private func serverExited(_ status: Int32) {
        guard !stopping, phase != .idle else { return }
        // Pendant la connexion, `openSockets` détecte l'arrêt et `start` décide (relance sans son ou échec).
        if phase == .running { fail("Le module de capture s'est arrêté (code \(status)).") }
    }

    private func fail(_ message: String, detail: String? = nil) {
        let full = detail.map { "\(message)\n\($0)" } ?? message
        stop()
        phase = .failed(full)
    }

    private func updateVideoSize(_ size: IntSize) {
        videoSize = size
        onVideoSizeChange?(size)
    }

    private func startFPSTimer() {
        fpsTimer?.invalidate()
        fpsTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.framesPerSecond = self.frameCounter
                self.frameCounter = 0
            }
        }
    }

    static func friendlyName(_ raw: String, fallback: String) -> String {
        let model = raw.replacingOccurrences(of: "-", with: "_")
        let parsed = ADBDevicesParser.parse("x device model:\(model)\n").first?.displayName
        return parsed.flatMap { $0 == "x" ? nil : $0 } ?? fallback
    }
}

public enum SessionError: LocalizedError {
    case serverMissing, timeout, serverStopped
    public var errorDescription: String? {
        switch self {
        case .serverMissing: return "Le module téléphone est absent de l'application (réinstalle KevMiroir)."
        case .serverStopped: return "Le module de capture s'est arrêté sur le téléphone."
        case .timeout: return "Le téléphone ne répond pas. Vérifie qu'il est déverrouillé et que le débogage USB est autorisé."
        }
    }
}

/// Permet de demander « le serveur tourne-t-il encore ? » depuis le thread de connexion.
private final class ProcessBox: @unchecked Sendable {
    private let process: Process?
    init(_ p: Process?) { process = p }
    var isRunning: Bool { process?.isRunning ?? false }
}
