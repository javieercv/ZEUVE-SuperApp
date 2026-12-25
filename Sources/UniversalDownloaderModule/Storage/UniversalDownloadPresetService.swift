import Foundation
import ZEUVEStorage

public final class UniversalDownloadPresetService: Sendable {
    public static let currentSchemaVersion = 3
    private let settings: SettingsRepository

    public init(settings: SettingsRepository) { self.settings = settings }

    public struct LoadResult: Sendable {
        public let presets: [UniversalDownloadPreset]
        public let warning: String?
    }

    public func load() throws -> [UniversalDownloadPreset] {
        try loadWithWarning().presets
    }

    public func loadWithWarning() throws -> LoadResult {
        let source = try storedKey()
        guard let source else {
            let defaults = Self.defaultPresets()
            try settings.set(defaults, forKey: UniversalDownloaderStorageKeys.presets)
            return LoadResult(presets: defaults, warning: nil)
        }
        guard let stored = try settings.recoverableValue(forKey: source, as: [UniversalDownloadPreset].self) else {
            try preserveRawValue(forKey: source)
            return LoadResult(
                presets: Self.defaultPresets(),
                warning: "Los presets guardados no se pueden leer. Se muestran los de fábrica y se ha conservado el valor original en un respaldo de los ajustes."
            )
        }
        let hasNewerSchema = stored.contains { $0.schemaVersion > Self.currentSchemaVersion }
        if hasNewerSchema { try preserveRawValue(forKey: source) }
        let migrated = stored.compactMap(migrate)
        if source != UniversalDownloaderStorageKeys.presets || migrated != stored {
            try settings.set(migrated, forKey: UniversalDownloaderStorageKeys.presets)
        }
        return LoadResult(
            presets: migrated,
            warning: hasNewerSchema
                ? "Algunos presets pertenecen a una versión más reciente y no se pueden usar aquí. Se ha conservado el valor original en un respaldo de los ajustes."
                : nil
        )
    }

    public func save(_ presets: [UniversalDownloadPreset]) throws {
        guard presets.allSatisfy({ $0.schemaVersion == Self.currentSchemaVersion }) else {
            throw UniversalDownloaderError.analysisFailed("Existe un preset con un esquema no compatible.")
        }
        do {
            if let source = try storedKey() {
                let stored = try settings.recoverableValue(forKey: source, as: [UniversalDownloadPreset].self)
                if stored == nil || stored?.contains(where: { $0.schemaVersion > Self.currentSchemaVersion }) == true {
                    try preserveRawValue(forKey: source)
                }
            }
        } catch {
            throw UniversalDownloaderError.analysisFailed("No se pueden guardar los presets porque no se ha podido leer o respaldar el valor anterior. Vuelve a cargar los ajustes o restaura los presets de fábrica.")
        }
        try settings.set(presets, forKey: UniversalDownloaderStorageKeys.presets)
    }

    public func restoreDefaults() throws -> [UniversalDownloadPreset] {
        // La restauración explícita no depende de poder decodificar el valor anterior.
        try preserveRawValue(forKey: UniversalDownloaderStorageKeys.presets)
        try preserveRawValue(forKey: UniversalDownloaderStorageKeys.Legacy.presets)
        let values = Self.defaultPresets()
        try settings.set(values, forKey: UniversalDownloaderStorageKeys.presets)
        return values
    }

    private func storedKey() throws -> String? {
        if try settings.containsValue(forKey: UniversalDownloaderStorageKeys.presets) {
            return UniversalDownloaderStorageKeys.presets
        }
        if try settings.containsValue(forKey: UniversalDownloaderStorageKeys.Legacy.presets) {
            return UniversalDownloaderStorageKeys.Legacy.presets
        }
        return nil
    }

    private func preserveRawValue(forKey key: String) throws {
        try settings.copyRawValueIfAbsent(fromKey: key, toKey: key + ".backup")
    }

    private func migrate(_ preset: UniversalDownloadPreset) -> UniversalDownloadPreset? {
        guard preset.schemaVersion <= Self.currentSchemaVersion else { return nil }
        var result = preset
        if result.schemaVersion < 3,
           result.name == "Mejor calidad compatible",
           result.settings.mode == .video,
           result.settings.maximumResolution == .best,
           [.automatic, .mp4].contains(result.settings.container),
           result.settings.exactVideoFormatID == nil,
           result.settings.exactAudioFormatID == nil {
            result.settings.mode = .original
            result.modifiedAt = Date()
        }
        result.schemaVersion = Self.currentSchemaVersion
        return result
    }

    public static func defaultPresets() -> [UniversalDownloadPreset] {
        var best = UniversalDownloadSettings()
        best.mode = .original
        var video1080 = best; video1080.mode = .video; video1080.maximumResolution = .p1080
        var video720 = best; video720.mode = .video; video720.maximumResolution = .p720
        var m4a = best; m4a.mode = .audio; m4a.audioOutput = .m4a
        var mp3 = best; mp3.mode = .audio; mp3.audioOutput = .mp3; mp3.mp3Bitrate = .kbps320
        var playlist = best; playlist.numberPlaylistItems = true; playlist.createPlaylistFolder = true; playlist.filenamePreset = .playlistIndexAndTitle
        var subtitles = video1080; subtitles.subtitles = .init(languages: ["es", "es-*"], includeAutomatic: true, embed: true, convertToSRT: false)
        return [
            .init(schemaVersion: currentSchemaVersion, name: "Mejor calidad compatible", settings: best, isFavorite: true),
            .init(schemaVersion: currentSchemaVersion, name: "Vídeo 1080p", settings: video1080),
            .init(schemaVersion: currentSchemaVersion, name: "Vídeo 720p", settings: video720),
            .init(schemaVersion: currentSchemaVersion, name: "Audio M4A", settings: m4a, isFavorite: true),
            .init(schemaVersion: currentSchemaVersion, name: "Audio MP3 320 kbps", settings: mp3),
            .init(schemaVersion: currentSchemaVersion, name: "Colección completa", settings: playlist),
            .init(schemaVersion: currentSchemaVersion, name: "Vídeo con subtítulos en español", settings: subtitles),
        ]
    }
}
