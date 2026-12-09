import Foundation

/// Tout ce que KevPlay sauvegarde : réglages + profils de jeu. Versionné.
public struct Library: Equatable, Codable, Sendable {
    public static let currentVersion = 1
    public static let formatTag = "kevmiroir.library"

    public var format: String = Library.formatTag
    public var version: Int = Library.currentVersion
    public var preset: QualityPreset = .balanced
    public var settings: StreamSettings = QualityPreset.balanced.settings
    public var profiles: [GameProfile] = GameProfile.seeded + GameProfile.starters
    public var activeProfileID: UUID?
    public var lastDeviceSerial: String?
    /// Profils fournis déjà proposés une fois (pour ne pas recréer un profil que l'utilisateur a supprimé).
    public var seededProfileIDs: [UUID] = GameProfile.seeded.map(\.id)

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case format, version, preset, settings, profiles, activeProfileID, lastDeviceSerial, seededProfileIDs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decodeIfPresent(String.self, forKey: .format) ?? Library.formatTag
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? Library.currentVersion
        preset = try c.decodeIfPresent(QualityPreset.self, forKey: .preset) ?? .balanced
        settings = try c.decodeIfPresent(StreamSettings.self, forKey: .settings) ?? preset.settings
        profiles = try c.decodeIfPresent([GameProfile].self, forKey: .profiles) ?? GameProfile.starters
        activeProfileID = try c.decodeIfPresent(UUID.self, forKey: .activeProfileID)
        lastDeviceSerial = try c.decodeIfPresent(String.self, forKey: .lastDeviceSerial)
        // Absent = sauvegarde d'avant l'ajout des profils fournis : rien n'a encore été proposé.
        seededProfileIDs = try c.decodeIfPresent([UUID].self, forKey: .seededProfileIDs) ?? []
    }

    /// Ajoute les profils fournis jamais proposés. Rend vrai si la bibliothèque a changé.
    @discardableResult
    public mutating func addNewSeededProfiles() -> Bool {
        var changed = false
        for p in GameProfile.seeded where !seededProfileIDs.contains(p.id) {
            if !profiles.contains(where: { $0.id == p.id }) { profiles.insert(p, at: 0) }
            seededProfileIDs.append(p.id)
            changed = true
        }
        return changed
    }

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

    /// Dossier de l'application (renommée KevMiroir → KevPlay) ; reprend l'ancienne sauvegarde au besoin.
    public static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return url(in: base)
    }

    static let folderName = "KevPlay"
    static let legacyFolderNames = ["KevMiroir"]

    /// Chemin de la bibliothèque dans `base`. Si elle n'existe pas encore mais qu'une sauvegarde de
    /// l'ancien nom existe, celle-ci est COPIÉE (jamais déplacée) avec sa copie `.bak` : rien n'est perdu.
    public static func url(in base: URL) -> URL {
        let fm = FileManager.default
        let folder = base.appendingPathComponent(folderName, isDirectory: true)
        let target = folder.appendingPathComponent("library.json")
        guard !fm.fileExists(atPath: target.path) else { return target }
        for legacy in legacyFolderNames {
            let old = base.appendingPathComponent(legacy, isDirectory: true).appendingPathComponent("library.json")
            guard fm.fileExists(atPath: old.path) else { continue }
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                try fm.copyItem(at: old, to: target)
                let oldBak = old.appendingPathExtension("bak")
                if fm.fileExists(atPath: oldBak.path) { try? fm.copyItem(at: oldBak, to: target.appendingPathExtension("bak")) }
            } catch {
                return old // copie impossible : on continue d'utiliser l'ancienne sauvegarde
            }
            break
        }
        return target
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
            lib.seededProfileIDs = []
            return (lib, 0)
        default:
            return (try JSONDecoder().decode(Library.self, from: data), version)
        }
    }
}
