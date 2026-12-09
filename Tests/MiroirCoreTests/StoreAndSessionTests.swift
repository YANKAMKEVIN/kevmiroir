import XCTest
@testable import MiroirCore

final class LibraryStoreTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("kevplay-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    var store: LibraryStore { LibraryStore(url: dir.appendingPathComponent("library.json")) }

    func testFreshThenRoundTrip() throws {
        let (fresh, outcome) = try store.load()
        XCTAssertEqual(outcome, .fresh)
        XCTAssertEqual(fresh.profiles.count, GameProfile.starters.count + GameProfile.seeded.count)
        var freshCopy = fresh
        XCTAssertFalse(freshCopy.addNewSeededProfiles(), "une bibliothèque neuve contient déjà les profils fournis")
        var lib = fresh
        lib.preset = .competition
        lib.activeProfileID = lib.profiles[1].id
        lib.lastDeviceSerial = "RFCX"
        try store.save(lib)
        let (loaded, o2) = try store.load()
        XCTAssertEqual(o2, .loaded)
        XCTAssertEqual(loaded, lib)
        XCTAssertEqual(loaded.activeProfile?.name, lib.profiles[1].name)
    }

    func testSecondSaveKeepsBackupOfPrevious() throws {
        var lib = Library(); lib.lastDeviceSerial = "A"
        try store.save(lib)
        lib.lastDeviceSerial = "B"
        try store.save(lib)
        let backup = try JSONDecoder().decode(Library.self, from: Data(contentsOf: store.backupURL))
        XCTAssertEqual(backup.lastDeviceSerial, "A")
    }

    func testCorruptFileRestoresFromBackupAndQuarantines() throws {
        var lib = Library(); lib.lastDeviceSerial = "A"
        try store.save(lib)
        lib.lastDeviceSerial = "B"
        try store.save(lib)
        try Data("{ pas du json".utf8).write(to: store.url)
        let (restored, outcome) = try store.load()
        XCTAssertEqual(outcome, .restoredFromBackup)
        XCTAssertEqual(restored.lastDeviceSerial, "A")
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(files.contains { $0.contains("corrupt") }, "\(files)")
        XCTAssertEqual(try store.load().1, .loaded, "le fichier restauré est réécrit")
    }

    func testCorruptWithoutBackupResets() throws {
        try Data([0xFF, 0x00]).write(to: store.url)
        XCTAssertEqual(try store.load().1, .resetAfterCorruption)
    }

    func testWrongFormatTagIsTreatedAsCorrupt() throws {
        try Data(#"{"format":"autre","version":1}"#.utf8).write(to: store.url)
        XCTAssertEqual(try store.load().1, .resetAfterCorruption)
    }

    func testNewerVersionIsRefusedAndFileUntouched() throws {
        let future = Data(#"{"format":"kevmiroir.library","version":99}"#.utf8)
        try future.write(to: store.url)
        XCTAssertThrowsError(try store.load()) { XCTAssertEqual($0 as? LibraryStore.StoreError, .newerVersion(99)) }
        XCTAssertEqual(try Data(contentsOf: store.url), future)
    }

    func testMigratesV0ProfilesOnly() throws {
        let profile = GameProfile(name: "Ancien", controls: [GameControl(kind: .tap(key: .space, at: NormalizedPoint(x: 0.5, y: 0.5)))])
        struct V0: Encodable { var profiles: [GameProfile] }
        try JSONEncoder().encode(V0(profiles: [profile])).write(to: store.url)
        let (lib, outcome) = try store.load()
        XCTAssertEqual(outcome, .migrated(from: 0))
        XCTAssertEqual(lib.profiles, [profile])
        XCTAssertEqual(lib.version, Library.currentVersion)
    }

    /// Sauvegarde v1 écrite avant l'ajout de `sendKeysToGame` et `seededProfileIDs` : elle doit se relire,
    /// puis recevoir une seule fois le profil Pokemake.
    func testOldV1FileWithoutNewFieldsLoadsAndGetsSeededOnce() throws {
        let old = """
        {"format":"kevmiroir.library","version":1,"preset":"competition",
         "settings":{"videoCodec":"h264","maxSize":1600,"maxFPS":120,"bitRate":16000000,"audio":true,"stayAwake":true,"turnScreenOff":false},
         "profiles":[{"id":"11111111-1111-4111-8111-111111111111","name":"Mon jeu","controls":[]}],
         "lastDeviceSerial":"R5CT"}
        """
        try Data(old.utf8).write(to: store.url)
        let loaded = try store.load()
        var lib = loaded.0
        let outcome = loaded.1
        XCTAssertEqual(outcome, .loaded)
        XCTAssertEqual(lib.preset, .competition)
        XCTAssertEqual(lib.profiles.map(\.name), ["Mon jeu"])
        XCTAssertFalse(lib.profiles[0].sendKeysToGame)
        XCTAssertTrue(lib.addNewSeededProfiles())
        XCTAssertEqual(lib.profiles.first?.id, GameProfile.pokemakeID)
        XCTAssertFalse(lib.addNewSeededProfiles())
        // Supprimé par l'utilisateur : il ne revient pas.
        lib.profiles.removeAll { $0.id == GameProfile.pokemakeID }
        try store.save(lib)
        var reloaded = try store.load().0
        XCTAssertFalse(reloaded.addNewSeededProfiles())
        XCTAssertFalse(reloaded.profiles.contains { $0.id == GameProfile.pokemakeID })
    }

    func testPokemakeProfile() throws {
        let p = GameProfile.pokemake
        XCTAssertTrue(p.sendKeysToGame)
        XCTAssertTrue(p.isPlayable)
        XCTAssertEqual(p.packageName, "dev.kevin.kanto2026")
        XCTAssertFalse(GameProfile(name: "vide").isPlayable)
        XCTAssertEqual(try JSONDecoder().decode(GameProfile.self, from: JSONEncoder().encode(p)), p)
    }

    // MARK: Renommage KevMiroir → KevPlay

    private func makeBase() throws -> URL {
        let base = dir.appendingPathComponent("support-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    func testFreshInstallUsesKevPlayFolder() throws {
        let base = try makeBase()
        let url = LibraryStore.url(in: base)
        XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, "KevPlay")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testOldKevMiroirLibraryIsCopiedOnce() throws {
        let base = try makeBase()
        let oldDir = base.appendingPathComponent("KevMiroir", isDirectory: true)
        try FileManager.default.createDirectory(at: oldDir, withIntermediateDirectories: true)
        var lib = Library()
        lib.profiles = [GameProfile(name: "Mon profil")]
        try LibraryStore(url: oldDir.appendingPathComponent("library.json")).save(lib)
        try LibraryStore(url: oldDir.appendingPathComponent("library.json")).save(lib) // crée le .bak

        let url = LibraryStore.url(in: base)
        XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, "KevPlay")
        XCTAssertEqual(try LibraryStore(url: url).load().0.profiles.map(\.name), ["Mon profil"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.appendingPathExtension("bak").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: oldDir.appendingPathComponent("library.json").path),
                      "l'ancienne sauvegarde est gardée")

        // Une fois copiée, la nouvelle sauvegarde n'est plus écrasée par l'ancienne.
        var newer = lib
        newer.profiles = [GameProfile(name: "Modifié dans KevPlay")]
        try LibraryStore(url: url).save(newer)
        XCTAssertEqual(try LibraryStore(url: LibraryStore.url(in: base)).load().0.profiles.map(\.name), ["Modifié dans KevPlay"])
    }

    func testDragonBallLegendsProfile() throws {
        let p = GameProfile.dragonBallLegends
        XCTAssertTrue(p.isPlayable)
        XCTAssertFalse(p.sendKeysToGame, "le jeu ne lit pas le clavier : tout passe par des touchers")
        XCTAssertEqual(p.packageName, "com.bandainamcoent.dblegends_ww")
        XCTAssertTrue(p.conflictingKeys.isEmpty)
        XCTAssertNil(p.aimControl)
        for c in p.controls {
            let a = c.kind.anchor
            XCTAssertTrue((0...1).contains(a.x) && (0...1).contains(a.y), "\(c.label ?? "?") hors écran")
        }
        let cards = (1...4).compactMap { n in p.controls.first { $0.kind.keys == [KeyID("Digit\(n)")] } }
        XCTAssertEqual(cards.count, 4)
        XCTAssertEqual(cards.map(\.kind.anchor.x), cards.map(\.kind.anchor.x).sorted(), "cartes de gauche à droite")
        XCTAssertEqual(try JSONDecoder().decode(GameProfile.self, from: JSONEncoder().encode(p)), p)
    }

    func testSoloLevelingAriseProfile() throws {
        let p = GameProfile.soloLevelingArise
        XCTAssertEqual(p.packageName, "com.netmarble.sololv")
        XCTAssertFalse(p.sendKeysToGame)
        guard case let .joystick(up, down, left, right, _, radius) = p.controls.first?.kind else {
            return XCTFail("le déplacement doit être un joystick")
        }
        XCTAssertEqual([up, left, down, right].map(\.rawValue), ["KeyW", "KeyA", "KeyS", "KeyD"], "ZQSD en AZERTY")
        XCTAssertGreaterThan(radius, 0)
        XCTAssertEqual(try JSONDecoder().decode(GameProfile.self, from: JSONEncoder().encode(p)), p)
    }

    /// Tous les profils fournis : identifiants uniques, jouables, sans conflit de touches, tout dans l'écran.
    func testEverySeededProfileIsConsistent() {
        let seeded = GameProfile.seeded
        XCTAssertEqual(Set(seeded.map(\.id)).count, seeded.count)
        for p in seeded {
            XCTAssertTrue(p.isPlayable, p.name)
            XCTAssertTrue(p.conflictingKeys.isEmpty, "\(p.name) : \(p.conflictingKeys)")
            for c in p.controls {
                let a = c.kind.anchor
                XCTAssertTrue((0...1).contains(a.x) && (0...1).contains(a.y), "\(p.name) / \(c.label ?? "?")")
            }
        }
    }

    /// Une bibliothèque qui avait déjà reçu Pokemake reçoit Dragon Ball Legends, une seule fois.
    func testNewSeededProfileReachesExistingLibrary() {
        var lib = Library()
        lib.seededProfileIDs = [GameProfile.pokemakeID]
        lib.profiles = [GameProfile.pokemake]
        XCTAssertTrue(lib.addNewSeededProfiles())
        XCTAssertEqual(lib.profiles.map(\.id),
                       [GameProfile.dragonBallLegendsID, GameProfile.soloLevelingAriseID, GameProfile.pokemakeID])
        XCTAssertFalse(lib.addNewSeededProfiles())
    }

    func testEveryControlKindSurvivesJSON() throws {
        for starter in GameProfile.starters {
            let data = try JSONEncoder().encode(starter)
            XCTAssertEqual(try JSONDecoder().decode(GameProfile.self, from: data), starter)
        }
        let swipe = GameControl(kind: .swipe(key: KeyID("KeyF"), from: NormalizedPoint(x: 0, y: 0), to: NormalizedPoint(x: 1, y: 1), durationMs: 120))
        XCTAssertEqual(try JSONDecoder().decode(GameControl.self, from: JSONEncoder().encode(swipe)), swipe)
    }
}

final class ServerCommandTests: XCTestCase {
    func testBalancedCommand() {
        let cmd = ServerCommand(scid: 0x1A2B, settings: QualityPreset.balanced.settings)
        let args = cmd.shellArguments
        XCTAssertEqual(Array(args.prefix(5)), ["CLASSPATH=/data/local/tmp/kevplay-server.jar", "app_process", "/",
                                               "com.genymobile.scrcpy.Server", "5.0.1"])
        XCTAssertTrue(args.contains("scid=00001a2b"))
        XCTAssertTrue(args.contains("tunnel_forward=true"))
        XCTAssertTrue(args.contains("max_size=1920"))
        XCTAssertTrue(args.contains("audio_codec=raw"))
        XCTAssertTrue(args.contains("stay_awake=true"))
        XCTAssertEqual(cmd.socketName, "scrcpy_00001a2b")
        XCTAssertEqual(cmd.socketOrder, [.video, .audio, .control])
    }

    func testQualityWithoutAudioOrMaxSize() {
        var s = QualityPreset.quality.settings
        s.audio = false
        s.stayAwake = false
        let cmd = ServerCommand(scid: 0xFFFF_FFFF, settings: s)
        let args = cmd.shellArguments
        XCTAssertTrue(args.contains("audio=false"))
        XCTAssertTrue(args.contains("video_codec=h265"))
        XCTAssertFalse(args.contains { $0.hasPrefix("max_size") })
        XCTAssertFalse(args.contains("stay_awake=true"))
        XCTAssertEqual(cmd.scid, 0x7FFF_FFFF, "scid sur 31 bits")
        XCTAssertEqual(cmd.socketOrder, [.video, .control])
    }

    func testControlCanBeDisabled() {
        var cmd = ServerCommand(scid: 1, settings: StreamSettings())
        cmd.control = false
        XCTAssertTrue(cmd.shellArguments.contains("control=false"))
    }

    func testArgumentsContainNoShellMetacharacters() {
        for preset in QualityPreset.allCases {
            for arg in ServerCommand(scid: 42, settings: preset.settings).shellArguments {
                XCTAssertNil(arg.rangeOfCharacter(from: CharacterSet(charactersIn: " ;'\"*$?&`#\\|<>[]{}()!~")), arg)
            }
        }
    }

    func testPresetsAreDistinctAndLabelled() {
        XCTAssertEqual(Set(QualityPreset.allCases.map(\.settings)).count, 3)
        for p in QualityPreset.allCases { XCTAssertFalse(p.title.isEmpty); XCTAssertFalse(p.subtitle.isEmpty); XCTAssertEqual(p.id, p.rawValue) }
        XCTAssertNotEqual(VideoCodecChoice.h264.label, VideoCodecChoice.h265.label)
    }
}

extension StreamSettings: Hashable {
    public func hash(into h: inout Hasher) { h.combine(maxSize); h.combine(maxFPS); h.combine(bitRate); h.combine(videoCodec) }
}

final class ADBDevicesParserTests: XCTestCase {
    func testParsesRealOutput() {
        let out = """
        * daemon started successfully
        List of devices attached
        adb-R5CT00TEST0-abCdE1._adb-tls-connect._tcp device product:e1sxeea model:SM_S921B device:e1s transport_id:1
        emulator-5554          device product:sdk_gphone64_arm64 model:sdk_gphone64_arm64 device:emu64a transport_id:3
        R58W123ABC unauthorized usb:1-1 transport_id:4
        R58W999 no permissions (user in plugdev group); see [http://developer.android.com/tools/device.html] usb:1-2
        192.168.1.20:5555 offline

        """
        let devices = ADBDevicesParser.parse(out)
        XCTAssertEqual(devices.map(\.serial), ["adb-R5CT00TEST0-abCdE1._adb-tls-connect._tcp", "emulator-5554", "R58W123ABC", "R58W999", "192.168.1.20:5555"])
        XCTAssertEqual(devices[0].displayName, "Galaxy S24")
        XCTAssertEqual(devices[0].transport, .wifi)
        XCTAssertTrue(devices[0].isReady)
        XCTAssertEqual(devices[1].transport, .emulator)
        XCTAssertEqual(devices[1].displayName, "Émulateur Android")
        XCTAssertEqual(devices[2].state, .unauthorized)
        XCTAssertEqual(devices[2].transport, .usb)
        XCTAssertEqual(devices[2].displayName, "R58W123ABC")
        XCTAssertEqual(devices[3].state, .noPermissions)
        XCTAssertEqual(devices[4].state, .offline)
        XCTAssertEqual(devices[4].transport, .wifi)
    }

    func testUnknownModelUsesSpaces() {
        let d = ADBDevicesParser.parse("ABC device model:Pixel_8_Pro\n")
        XCTAssertEqual(d.first?.displayName, "Pixel 8 Pro")
        XCTAssertEqual(d.first?.id, "ABC")
    }

    func testEmpty() {
        XCTAssertTrue(ADBDevicesParser.parse("List of devices attached\n\n").isEmpty)
    }
}

final class KeyIDTests: XCTestCase {
    func testMacTableIsInjectiveAndComplete() {
        XCTAssertEqual(Set(MacKeyCodes.table.values).count, MacKeyCodes.table.count)
        XCTAssertEqual(MacKeyCodes.keyID(forMacKeyCode: 0x0D), KeyID("KeyW"))
        XCTAssertEqual(MacKeyCodes.keyID(forMacKeyCode: 0x31), .space)
        XCTAssertEqual(MacKeyCodes.keyID(forMacKeyCode: 0x7A), KeyID("F1"))
        XCTAssertNil(MacKeyCodes.keyID(forMacKeyCode: 0xFFFF))
    }

    func testEveryKeyboardKeyExceptMetaMapsToAndroid() {
        let unmapped = MacKeyCodes.table.values.filter { MacKeyCodes.androidKeycode(for: $0) == nil }
        XCTAssertEqual(Set(unmapped.map(\.rawValue)), ["MetaLeft", "MetaRight", "IntlBackslash"])
    }

    func testAndroidCodes() {
        XCTAssertEqual(MacKeyCodes.androidKeycode(for: KeyID("KeyA")), AndroidKeycode(rawValue: 29))
        XCTAssertEqual(MacKeyCodes.androidKeycode(for: KeyID("KeyZ")), AndroidKeycode(rawValue: 54))
        XCTAssertEqual(MacKeyCodes.androidKeycode(for: KeyID("Digit0")), AndroidKeycode(rawValue: 7))
        XCTAssertEqual(MacKeyCodes.androidKeycode(for: KeyID("F12")), AndroidKeycode(rawValue: 142))
        XCTAssertNil(AndroidKeycode.letter("é"))
        XCTAssertNil(AndroidKeycode.digit(10))
        XCTAssertNil(AndroidKeycode.function(13))
        XCTAssertNil(MacKeyCodes.androidKeycode(for: .mouseLeft))
    }

    func testLabels() {
        XCTAssertEqual(KeyID("KeyQ").shortLabel, "Q")
        XCTAssertEqual(KeyID("Digit4").shortLabel, "4")
        XCTAssertEqual(KeyID.mouseLeft.shortLabel, "Clic G")
        XCTAssertEqual(KeyID.space.shortLabel, "Espace")
        XCTAssertEqual(KeyID("F5").shortLabel, "F5")
        XCTAssertTrue(KeyID.mouseRight.isMouse)
        XCTAssertFalse(KeyID.space.isMouse)
        XCTAssertTrue(KeyID("A") < KeyID("B"))
        XCTAssertEqual(KeyID("X").description, "X")
    }
}
