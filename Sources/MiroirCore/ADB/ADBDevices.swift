import Foundation

/// Un téléphone vu par `adb devices -l`.
public struct ADBDevice: Identifiable, Hashable, Sendable {
    public enum State: String, Sendable { case device, unauthorized, offline, noPermissions = "no permissions", other }
    public enum Transport: Sendable { case usb, wifi, emulator }

    public var serial: String
    public var state: State
    public var model: String?
    public var product: String?
    public var deviceName: String?

    public var id: String { serial }

    public var transport: Transport {
        if serial.hasPrefix("emulator-") { return .emulator }
        if serial.contains("._adb-tls-connect.") || serial.contains(":") { return .wifi }
        return .usb
    }

    /// Nom lisible : « Galaxy S24 » plutôt que « SM_S921B ».
    public var displayName: String {
        if let m = model, let friendly = Self.friendlyNames[m] { return friendly }
        if transport == .emulator { return "Émulateur Android" }
        return model?.replacingOccurrences(of: "_", with: " ") ?? serial
    }

    public var isReady: Bool { state == .device }

    /// Nom commercial d'un modèle connu (« SM-S921B » ou « SM_S921B » → « Galaxy S24 »).
    public static func friendlyName(forModel model: String) -> String? {
        friendlyNames[model.replacingOccurrences(of: "-", with: "_")]
    }

    static let friendlyNames: [String: String] = [
        "SM_S921B": "Galaxy S24", "SM_S921U": "Galaxy S24", "SM_S926B": "Galaxy S24+", "SM_S928B": "Galaxy S24 Ultra",
        "SM_A175F": "Galaxy A17", "SM_A176B": "Galaxy A17 5G", "SM_A175B": "Galaxy A17",
    ]
}

public enum ADBDevicesParser {
    /// Analyse la sortie de `adb devices -l`.
    public static func parse(_ output: String) -> [ADBDevice] {
        var result: [ADBDevice] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("List of devices") || line.hasPrefix("*") { continue }
            let tokens = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard tokens.count >= 2 else { continue }
            let serial = tokens[0]
            var rest = Array(tokens.dropFirst())
            let state: ADBDevice.State
            if rest.count >= 2, rest[0] == "no", rest[1] == "permissions" {
                state = .noPermissions
                rest.removeFirst(2)
            } else {
                state = ADBDevice.State(rawValue: rest[0]) ?? .other
                rest.removeFirst()
            }
            var props: [String: String] = [:]
            for t in rest {
                let kv = t.split(separator: ":", maxSplits: 1).map(String.init)
                if kv.count == 2 { props[kv[0]] = kv[1] }
            }
            result.append(ADBDevice(serial: serial, state: state, model: props["model"],
                                    product: props["product"], deviceName: props["device"]))
        }
        return result
    }
}

