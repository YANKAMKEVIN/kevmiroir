import Foundation
import MiroirCore

public enum ADBError: LocalizedError, Equatable {
    case notInstalled
    case commandFailed(command: String, status: Int32, output: String)

    public var errorDescription: String? {
        switch self {
        case .notInstalled:
            return "adb est introuvable. Installe-le avec « brew install --cask android-platform-tools »."
        case let .commandFailed(command, status, output):
            return "adb \(command) a échoué (code \(status)) : \(output.trimmingCharacters(in: .whitespacesAndNewlines))"
        }
    }
}

/// Petit client `adb` : exécute les commandes et renvoie leur sortie.
public struct ADBClient: Sendable {
    public let executable: URL

    /// Emplacements habituels sur Mac (Homebrew Apple Silicon/Intel, SDK Android Studio).
    public static func candidatePaths(home: String = NSHomeDirectory(), environmentPath: String? = ProcessInfo.processInfo.environment["PATH"]) -> [String] {
        var paths = ["/opt/homebrew/bin/adb", "/usr/local/bin/adb", "\(home)/Library/Android/sdk/platform-tools/adb"]
        for dir in (environmentPath ?? "").split(separator: ":") { paths.append("\(dir)/adb") }
        var seen = Set<String>()
        return paths.filter { seen.insert($0).inserted }
    }

    public static func locate() throws -> ADBClient {
        for p in candidatePaths() where FileManager.default.isExecutableFile(atPath: p) {
            return ADBClient(executable: URL(fileURLWithPath: p))
        }
        throw ADBError.notInstalled
    }

    public init(executable: URL) { self.executable = executable }

    @discardableResult
    public func run(_ args: [String], serial: String? = nil, timeout: TimeInterval = 20) async throws -> String {
        let full = (serial.map { ["-s", $0] } ?? []) + args
        let exe = executable
        return try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = exe
                p.arguments = full
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = pipe
                do { try p.run() } catch { cont.resume(throwing: error); return }
                let deadline = DispatchTime.now() + timeout
                DispatchQueue.global().asyncAfter(deadline: deadline) { if p.isRunning { p.terminate() } }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                let out = String(decoding: data, as: UTF8.self)
                if p.terminationStatus == 0 {
                    cont.resume(returning: out)
                } else {
                    cont.resume(throwing: ADBError.commandFailed(command: args.first ?? "", status: p.terminationStatus, output: out))
                }
            }
        }
    }

    public func devices() async throws -> [ADBDevice] {
        ADBDevicesParser.parse(try await run(["devices", "-l"]))
    }

    /// Lance une commande longue (le serveur) ; la sortie est transmise ligne par ligne.
    public func spawn(_ args: [String], serial: String, onOutput: @escaping @Sendable (String) -> Void,
                      onExit: @escaping @Sendable (Int32) -> Void) throws -> Process {
        let p = Process()
        p.executableURL = executable
        p.arguments = ["-s", serial] + args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            onOutput(String(decoding: d, as: UTF8.self))
        }
        p.terminationHandler = { onExit($0.terminationStatus) }
        try p.run()
        return p
    }
}
