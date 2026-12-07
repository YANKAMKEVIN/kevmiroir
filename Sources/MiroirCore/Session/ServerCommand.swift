/// Construit la commande `adb shell` qui démarre scrcpy-server sur le téléphone.
public struct ServerCommand: Equatable, Sendable {
    public static let serverVersion = "5.0.1"
    public static let devicePath = "/data/local/tmp/kevmiroir-server.jar"

    /// Identifiant de session (31 bits) : nom de socket unique `scrcpy_xxxxxxxx`.
    public var scid: UInt32
    public var settings: StreamSettings
    public var control: Bool = true

    public init(scid: UInt32, settings: StreamSettings) {
        self.scid = scid & 0x7FFF_FFFF
        self.settings = settings
    }

    public var socketName: String { "scrcpy_" + Self.hex8(scid) }

    /// Arguments après `adb -s <série> shell`.
    public var shellArguments: [String] {
        var a = ["CLASSPATH=\(Self.devicePath)", "app_process", "/", "com.genymobile.scrcpy.Server",
                 Self.serverVersion,
                 "scid=\(Self.hex8(scid))",
                 "log_level=info",
                 "tunnel_forward=true",
                 "video_codec=\(settings.videoCodec.rawValue)",
                 "video_bit_rate=\(settings.bitRate)",
                 "max_fps=\(settings.maxFPS)"]
        if settings.maxSize > 0 { a.append("max_size=\(settings.maxSize)") }
        if settings.audio {
            // PCM brut : aucune latence d'encodage, décodage trivial côté Mac (USB le permet largement).
            a.append("audio_codec=raw")
        } else {
            a.append("audio=false")
        }
        if !control { a.append("control=false") }
        if settings.stayAwake { a.append("stay_awake=true") }
        a.append("clipboard_autosync=true")
        return a
    }

    static func hex8(_ v: UInt32) -> String {
        let s = String(v, radix: 16)
        return String(repeating: "0", count: max(0, 8 - s.count)) + s
    }
}

/// Ordre d'ouverture des sockets imposé par le serveur (une connexion par flux).
public enum SocketRole: String, Sendable { case video, audio, control }

public extension ServerCommand {
    var socketOrder: [SocketRole] { settings.audio ? [.video, .audio, .control] : [.video, .control] }
}
