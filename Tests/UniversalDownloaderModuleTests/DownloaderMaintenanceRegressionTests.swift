import Foundation
import XCTest
@testable import UniversalDownloaderModule
import ZEUVEStorage
import ZEUVEEngines

final class DownloaderMaintenanceRegressionTests: XCTestCase {
    private var root: URL!
    private var database: SQLiteDatabase!
    private var settings: SettingsRepository!
    private let presetsKey = UniversalDownloaderStorageKeys.presets
    private var backupKey: String { presetsKey + ".backup" }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZEUVE-Mantenimiento-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        database = try SQLiteDatabase(url: root.appendingPathComponent("ajustes.sqlite"))
        settings = try SettingsRepository(database: database)
    }

    override func tearDownWithError() throws {
        settings = nil
        database = nil
        try FileManager.default.removeItem(at: root)
    }

    func testOriginReplacementSucceeds() throws {
        let (file, temporary) = try videoFiles()
        try DownloadOriginFileReplacement(fileManager: FileManager()).replace(file, with: temporary)
        XCTAssertEqual(try Data(contentsOf: file), Data("nuevo verificado".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporary.path))
        XCTAssertTrue(try backupFiles().isEmpty)
    }

    func testOriginPlacementFailureRestoresOriginal() throws {
        let (file, temporary) = try videoFiles()
        XCTAssertThrowsError(try DownloadOriginFileReplacement(fileManager: FailingOriginFileManager(placementFails: true))
            .replace(file, with: temporary)) { XCTAssertFalse($0 is DownloadOriginRestorationError) }
        XCTAssertEqual(try Data(contentsOf: file), Data("original".utf8))
        XCTAssertTrue(try backupFiles().isEmpty)
    }

    func testOriginRestorationFailureIsReportedAndNeverDeletesTheOriginal() throws {
        let (file, temporary) = try videoFiles()
        XCTAssertThrowsError(try DownloadOriginFileReplacement(
            fileManager: FailingOriginFileManager(placementFails: true, restorationFails: true)
        ).replace(file, with: temporary)) { XCTAssertTrue($0 is DownloadOriginRestorationError) }
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(backupFiles().first)), Data("original".utf8))
    }

    func testOriginBackupDeletionFailureKeepsVerifiedVideo() throws {
        let (file, temporary) = try videoFiles()
        XCTAssertNoThrow(try DownloadOriginFileReplacement(fileManager: FailingOriginFileManager(deletionFails: true))
            .replace(file, with: temporary))
        XCTAssertEqual(try Data(contentsOf: file), Data("nuevo verificado".utf8))
    }

    @MainActor
    func testOriginFailuresGiveOneTruthfulResultPerItem() async throws {
        let previousDataDirectory = getenv("ZEUVE_DATA_DIR").map { String(cString: $0) }
        let dataDirectory = root.appendingPathComponent("datos")
        setenv("ZEUVE_DATA_DIR", dataDirectory.path, 1)
        defer {
            if let previousDataDirectory { setenv("ZEUVE_DATA_DIR", previousDataDirectory, 1) }
            else { unsetenv("ZEUVE_DATA_DIR") }
        }
        let engine = root.appendingPathComponent("motor-ficticio.py")
        try Data("""
        #!/usr/bin/env python3
        import json,pathlib,sys
        if '--paths' in sys.argv:
            home=next(a[5:] for a in sys.argv if a.startswith('home:'))
            (pathlib.Path(home)/'video.mp4').write_bytes(b'original')
        elif '-show_entries' in sys.argv:
            print(json.dumps({'format':{'format_name':'mp4','duration':'1','tags':{'source':'https://example.com/page'}},'streams':[{'codec_type':'video'}]}))
        else:
            pathlib.Path(sys.argv[-1]).write_bytes(b'nuevo verificado')

        """.utf8).write(to: engine)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: engine.path)
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let registry = try EngineRegistry(resourceRoot: repository.appendingPathComponent("Resources/Engines"))
        let overrides = EngineOverrideManager(root: root.appendingPathComponent("motores"))
        for name in ["yt-dlp", "ffmpeg", "ffprobe"] {
            try overrides.installLocalExecutable(named: name, version: "fixture", source: engine, channel: .stable)
        }
        let locator = UniversalDownloaderEngineLocator(registry: registry, overrideManager: overrides)
        let page = URL(string: "https://example.com/page")!
        let item = UniversalDownloadItem(canonicalID: "primero", sourceURL: page, title: "Primero",
                                         downloadSource: .pageDiscovered, pageOrigin: .init(pageURL: page),
                                         platform: .webpage, mediaKind: .video)
        var options = UniversalDownloadSettings(mode: .original)
        options.pageSource.embedSourceMetadata = true
        options.pageSource.applyMacOSWhereFrom = false
        // Estado esperado y si pueden quedar temporales (solo cuando el propio borrado falla).
        let cases: [(@Sendable () -> FailingOriginFileManager, DownloadItemResultStatus, Bool)] = [
            ({ FailingOriginFileManager() }, .completed, false),
            ({ FailingOriginFileManager(placementFails: true) }, .completed, false),
            ({ FailingOriginFileManager(placementFails: true, restorationFails: true) }, .failed, false),
            ({ FailingOriginFileManager(deletionFails: true) }, .completed, true),
            ({ FailingOriginFileManager(placementFails: true, restorationFails: true,
                                        failure: NSError(domain: NSPOSIXErrorDomain, code: 28)) }, .failed, false),
            ({ FailingOriginFileManager(placementFails: true, restorationFails: true,
                                        failure: CancellationError()) }, .cancelled, false),
            ({ FailingOriginFileManager(placementFails: true,
                                        failure: NSError(domain: NSPOSIXErrorDomain, code: 28)) }, .failed, false),
            ({ FailingOriginFileManager(placementFails: true,
                                        failure: CancellationError()) }, .cancelled, false),
            ({ FailingOriginFileManager(deletionFails: true,
                                        failure: NSError(domain: NSPOSIXErrorDomain, code: 28)) }, .completed, true),
        ]
        for (index, entry) in cases.enumerated() {
            let output = root.appendingPathComponent("salida-\(index)")
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let manager = entry.0()
            let result = try await UniversalDownloadService(locator: locator, fileManager: manager)
                .execute(plan: .init(items: [item], settings: options, outputFolder: output))
            XCTAssertEqual(result.items.map(\.status), [entry.1], "Caso \(index)")
            XCTAssertEqual(result.wasCancelled, entry.1 == .cancelled)
            let workspaces = (try? FileManager.default.contentsOfDirectory(
                atPath: dataDirectory.appendingPathComponent("Temporary/YouTube").path)) ?? []
            XCTAssertEqual(workspaces.isEmpty, !entry.2, "Caso \(index)")
            XCTAssertEqual(result.warnings.contains { $0.contains("archivos temporales") }, entry.2, "Caso \(index)")
            if index == 1 { XCTAssertTrue(result.warnings.contains { $0.contains("se conserva sin cambios") }) }
            if index == 2 { XCTAssertTrue(result.items.first?.userMessage?.contains("Vuelve a descargarlo") == true) }
            if index == 2 { XCTAssertFalse(result.warnings.contains { $0.contains("se conserva sin cambios") }) }
            if index == 0 || index == 3 || index == 8 {
                let published = try XCTUnwrap(result.items.first?.outputFiles.first)
                XCTAssertEqual(try Data(contentsOf: published), Data("nuevo verificado".utf8))
            }
            if index == 4 { XCTAssertEqual(result.items.first?.userMessage, DownloadDiskFullError.message) }
            // Cada caso es dueño de sus espacios temporales, incluidos los conservados para recuperar.
            try FileManager.default.removeItem(at: dataDirectory)
        }
    }

    func testAbandonedWorkspacesAreRemovedOnlyWhenOldAndOwned() throws {
        let base = root.appendingPathComponent("temporales")
        let old = try DownloadWorkspace(operationID: UUID(), baseDirectory: base)
        let recent = try DownloadWorkspace(operationID: UUID(), baseDirectory: base)
        let foreign = base.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: foreign, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: foreign.appendingPathComponent("operation.json"))
        let past = Date(timeIntervalSinceNow: -90_000)
        for url in [old.root, foreign] { try FileManager.default.setAttributes([.modificationDate: past], ofItemAtPath: url.path) }
        DownloadWorkspace.cleanAbandoned(baseDirectory: base)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.root.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: recent.root.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: foreign.path))
    }

    func testUnreadablePresetsAreBackedUpBeforeSavingDefaults() throws {
        let raw = Data("contenido ficticio ilegible".utf8)
        try putRaw(raw)
        let service = UniversalDownloadPresetService(settings: settings)
        let loaded = try service.loadWithWarning()
        XCTAssertEqual(loaded.presets.count, 7)
        XCTAssertNotNil(loaded.warning)
        XCTAssertEqual(try rawValue(backupKey), raw)
        XCTAssertEqual(try rawValue(presetsKey), raw)
        try service.save(loaded.presets)
        XCTAssertEqual(try rawValue(backupKey), raw)
        XCTAssertEqual(try settings.value(forKey: presetsKey, as: [UniversalDownloadPreset].self), loaded.presets)
    }

    func testNewerSchemaMixedWithValidPresetsIsBackedUpBeforeMigration() throws {
        let valid = UniversalDownloadPreset(schemaVersion: UniversalDownloadPresetService.currentSchemaVersion,
                                            name: "Válido", settings: UniversalDownloadSettings())
        let future = UniversalDownloadPreset(schemaVersion: UniversalDownloadPresetService.currentSchemaVersion + 1,
                                             name: "Futuro", settings: UniversalDownloadSettings())
        try settings.set([valid, future], forKey: presetsKey)
        let raw = try rawValue(presetsKey)
        let loaded = try UniversalDownloadPresetService(settings: settings).loadWithWarning()
        XCTAssertEqual(loaded.presets, [valid])
        XCTAssertNotNil(loaded.warning)
        XCTAssertEqual(try rawValue(backupKey), raw)
        XCTAssertEqual(try settings.value(forKey: presetsKey, as: [UniversalDownloadPreset].self), [valid])
    }

    func testExistingPresetBackupIsNeverOverwritten() throws {
        let previous = Data("primer respaldo ficticio".utf8)
        try putRaw(previous, key: backupKey)
        try putRaw(Data("otro valor ilegible".utf8))
        let service = UniversalDownloadPresetService(settings: settings)
        _ = try service.loadWithWarning()
        try service.save(UniversalDownloadPresetService.defaultPresets())
        _ = try service.restoreDefaults()
        XCTAssertEqual(try rawValue(backupKey), previous)
    }

    func testNewInstallationHasNoWarningOrBackup() throws {
        let loaded = try UniversalDownloadPresetService(settings: settings).loadWithWarning()
        XCTAssertEqual(loaded.presets.count, 7)
        XCTAssertNil(loaded.warning)
        XCTAssertFalse(try settings.containsValue(forKey: backupKey))
    }

    func testNormalPresetLoadHasNoWarningOrBackup() throws {
        let presets = UniversalDownloadPresetService.defaultPresets()
        try settings.set(presets, forKey: presetsKey)
        let raw = try rawValue(presetsKey)
        let service = UniversalDownloadPresetService(settings: settings)
        let loaded = try service.loadWithWarning()
        XCTAssertEqual(loaded.presets, presets)
        XCTAssertNil(loaded.warning)
        XCTAssertEqual(try service.load(), presets)
        XCTAssertEqual(try rawValue(presetsKey), raw)
        XCTAssertFalse(try settings.containsValue(forKey: backupKey))
    }

    func testSaveWithoutLoadingFirstProtectsUnreadableAndFutureValues() throws {
        let service = UniversalDownloadPresetService(settings: settings)
        try putRaw(Data("ilegible sin carga previa".utf8))
        let raw = try rawValue(presetsKey)
        try service.save(UniversalDownloadPresetService.defaultPresets())
        XCTAssertEqual(try rawValue(backupKey), raw)
        try settings.removeValue(forKey: backupKey)
        let future = UniversalDownloadPreset(schemaVersion: 999, name: "Futuro", settings: .init())
        try settings.set([future], forKey: presetsKey)
        let futureRaw = try rawValue(presetsKey)
        try service.save(UniversalDownloadPresetService.defaultPresets())
        XCTAssertEqual(try rawValue(backupKey), futureRaw)
    }

    func testReadFailureDoesNotSilentlyLoadOrSave() throws {
        let service = UniversalDownloadPresetService(settings: settings)
        try database.execute("ALTER TABLE settings RENAME TO settings_temporal")
        XCTAssertThrowsError(try service.loadWithWarning())
        XCTAssertThrowsError(try service.save(UniversalDownloadPresetService.defaultPresets())) { error in
            XCTAssertTrue(error.localizedDescription.contains("No se pueden guardar los presets"))
        }
        try database.execute("ALTER TABLE settings_temporal RENAME TO settings")
        XCTAssertNil(try service.loadWithWarning().warning)
        XCTAssertNoThrow(try service.save(UniversalDownloadPresetService.defaultPresets()))
    }

    func testLegacyUnreadablePresetsAreAlsoBackedUp() throws {
        let key = UniversalDownloaderStorageKeys.Legacy.presets
        let raw = Data("preset antiguo ilegible".utf8)
        try putRaw(raw, key: key)
        let service = UniversalDownloadPresetService(settings: settings)
        XCTAssertNotNil(try service.loadWithWarning().warning)
        try service.save(UniversalDownloadPresetService.defaultPresets())
        XCTAssertEqual(try rawValue(key + ".backup"), raw)
    }

    private func videoFiles() throws -> (URL, URL) {
        let file = root.appendingPathComponent("vídeo-\(UUID().uuidString).mp4")
        let temporary = root.appendingPathComponent("temporal-\(UUID().uuidString).mp4")
        try Data("original".utf8).write(to: file)
        try Data("nuevo verificado".utf8).write(to: temporary)
        return (file, temporary)
    }

    private func backupFiles() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(".zeuve-origin-backup-") }
    }

    private func putRaw(_ data: Data, key: String? = nil) throws {
        try database.execute("INSERT OR REPLACE INTO settings(key, value, updated_at) VALUES(?, ?, ?)",
                             bindings: [.text(key ?? presetsKey), .blob(data), .text("prueba")])
    }

    private func rawValue(_ key: String) throws -> Data? {
        try database.query("SELECT value FROM settings WHERE key = ?", bindings: [.text(key)]).first?.blob("value")
    }
}

private final class FailingOriginFileManager: FileManager, @unchecked Sendable {
    private let placementFails: Bool
    private let restorationFails: Bool
    private let deletionFails: Bool
    private let failure: Error

    init(placementFails: Bool = false, restorationFails: Bool = false, deletionFails: Bool = false,
         failure: Error = CocoaError(.fileWriteNoPermission)) {
        self.placementFails = placementFails
        self.restorationFails = restorationFails
        self.deletionFails = deletionFails
        self.failure = failure
        super.init()
    }

    override func moveItem(at source: URL, to destination: URL) throws {
        if source.lastPathComponent.hasPrefix("temporal-") || source.lastPathComponent.hasPrefix(".zeuve-origin-")
            && !source.lastPathComponent.hasPrefix(".zeuve-origin-backup-") {
            if placementFails { throw failure }
        }
        if source.lastPathComponent.hasPrefix(".zeuve-origin-backup-"), restorationFails { throw failure }
        try super.moveItem(at: source, to: destination)
    }

    override func removeItem(at URL: URL) throws {
        if URL.lastPathComponent.hasPrefix(".zeuve-origin-backup-"), deletionFails { throw failure }
        try super.removeItem(at: URL)
    }
}
