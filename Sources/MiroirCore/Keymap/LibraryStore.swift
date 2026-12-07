import Foundation

/// Tout ce que KevMiroir sauvegarde : réglages + profils de jeu. Versionné.
public struct Library: Equatable, Codable, Sendable {
    public static let currentVersion = 1
    public static let formatTag = "kevmiroir.library"

    public var format: String = Library.formatTag
    public var version: Int = Library.currentVersion
    public var preset: QualityPreset = .balanced
    public var settings: StreamSettings = QualityPreset.balanced.settings
    public var profiles: [GameProfile] = GameProfile.starters
    public var activeProfileID: UUID?
    public var lastDeviceSerial: String?

    public init() {}

    public var activeProfile: GameProfile? {
        guard let id = activeProfileID else { return nil }
        return profiles.first { $0.id == id }
    }
}

/// Lecture/écriture robuste de la bibliothèque :
/// - écriture atomique (fichier temporaire + renommage) ;
/// - copie `.bak` de la dernière version valide ;
/// - fichier illisible → mis de côté (`.corrupt-…`), restauration depuis `.bak`, sinon valeurs par défaut ;
/// - migrations des versions précédentes ; version future → refus sans rien écraser.
public struct LibraryStore: Sendable {
    public enum LoadOutcome: Equatable, Sendable {
        case fresh, loaded, migrated(from: Int), restoredFromBackup, resetAfterCorruption
    }
    public enum StoreError: Error, Equatable { case newerVersion(Int) }

    public let url: URL
    public var backupURL: URL { url.appendingPathExtension("bak") }

    public init(url: URL) { self.url = url }

    public static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("KevMiroir", isDirectory: true).appendingPathComponent("library.json")
    }

    public func load() throws -> (Library, LoadOutcome) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return (Library(), .fresh) }
        do {
            let (lib, from) = try Self.decode(Data(contentsOf: url))
            return (lib, from == Library.currentVersion ? .loaded : .migrated(from: from))
        } catch let e as StoreError {
            throw e
        } catch {
            let stamp = Int(Date().timeIntervalSince1970)
            let quarantine = url.deletingPathExtension().appendingPathExtension("corrupt-\(stamp).json")
            try? fm.moveItem(at: url, to: quarantine)
            if let data = try? Data(contentsOf: backupURL), let (lib, _) = try? Self.decode(data) {
                try? save(lib)
                return (lib, .restoredFromBackup)
            }
            return (Library(), .resetAfterCorruption)
        }
    }

    public func save(_ library: Library) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(library)
        if fm.fileExists(atPath: url.path) {
            // La version actuelle est valide (on vient de la charger) : elle devient la sauvegarde.
            if let current = try? Data(contentsOf: url), (try? Self.decode(current)) != nil {
                try? current.write(to: backupURL, options: .atomic)
            }
        }
        try data.write(to: url, options: .atomic)
    }

    /// Décode n'importe quelle version connue et la migre vers la version courante.
    static func decode(_ data: Data) throws -> (Library, Int) {
        struct Header: Decodable { var format: String?; var version: Int? }
        let header = try JSONDecoder().decode(Header.self, from: data)
        guard header.format == nil || header.format == Library.formatTag else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "format inconnu"))
        }
        let version = header.version ?? 0
        if version > Library.currentVersion { throw StoreError.newerVersion(version) }
        switch version {
        case 0:
            // v0 (prototype) : uniquement une liste de profils à la racine.
            struct V0: Decodable { var profiles: [GameProfile] }
            var lib = Library()
            lib.profiles = try JSONDecoder().decode(V0.self, from: data).profiles
            return (lib, 0)
        default:
            return (try JSONDecoder().decode(Library.self, from: data), version)
        }
    }
}
