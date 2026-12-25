import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Recuerda los elementos ocultos que ZEUVE crea junto al resultado mientras lo publica.
/// Cada uno se anota antes de existir. Tras un cierre brusco solo se limpian los anotados:
/// nunca se busca por nombre en las carpetas del usuario.
public final class PublicationTemporaryRegistry: @unchecked Sendable {
    public static let publishPrefix = ".zeuve-publish-"
    public static let backupPrefix = ".zeuve-backup-"
    public static let shared = PublicationTemporaryRegistry()

    private struct Entry: Codable {
        let temporaryPath: String
        /// Solo para copias de seguridad: dónde debe volver si la sustitución no terminó.
        let restorePath: String?
    }

    /// Mientras vive, el archivo de anotación permanece bloqueado; otra instancia lo respeta.
    public final class Ticket: @unchecked Sendable {
        public let url: URL
        private let record: URL?
        private let descriptor: Int32
        private let lock = NSLock()
        private var closed = false

        fileprivate init(url: URL, record: URL?, descriptor: Int32) {
            self.url = url; self.record = record; self.descriptor = descriptor
        }

        /// La anotación desaparece solo cuando el temporal ya no existe.
        public func close(fileManager: FileManager = .default) {
            lock.lock(); defer { lock.unlock() }
            guard !closed else { return }
            closed = true
            if let record, !PublicationTemporaryRegistry.exists(url) { try? fileManager.removeItem(at: record) }
            if descriptor >= 0 { Self.closeDescriptor(descriptor) }
        }

        private static func closeDescriptor(_ value: Int32) {
            #if canImport(Darwin)
            Darwin.close(value)
            #else
            Glibc.close(value)
            #endif
        }

        deinit { close() }
    }

    private let explicitDirectory: URL?
    public init(directory: URL? = nil) { explicitDirectory = directory }

    private func directory(_ fileManager: FileManager) throws -> URL {
        let url = try explicitDirectory ?? AppPaths.applicationSupport(fileManager: fileManager)
            .appendingPathComponent("Temporary/Publications", isDirectory: true)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Reserva un nombre oculto. No poder anotarlo no impide publicar: en ese caso solo se
    /// pierde la limpieza posterior a un cierre brusco.
    public func reserve(in parent: URL, restoring original: URL? = nil, fileManager: FileManager = .default) -> Ticket {
        let prefix = original == nil ? Self.publishPrefix : Self.backupPrefix
        let url = parent.standardizedFileURL.appendingPathComponent(prefix + UUID().uuidString)
        guard let folder = try? directory(fileManager),
              let data = try? JSONEncoder().encode(Entry(temporaryPath: url.path, restorePath: original?.standardizedFileURL.path)) else {
            return Ticket(url: url, record: nil, descriptor: -1)
        }
        let record = folder.appendingPathComponent(UUID().uuidString + ".json")
        let descriptor = open(record.path, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return Ticket(url: url, record: nil, descriptor: -1) }
        let written = data.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0, written == data.count, fsync(descriptor) == 0 else {
            try? fileManager.removeItem(at: record)
            return Ticket(url: url, record: nil, descriptor: descriptor)
        }
        return Ticket(url: url, record: record, descriptor: descriptor)
    }

    /// Limpia lo que quedó de cierres anteriores. Conserva las anotaciones de discos ausentes.
    @discardableResult
    public func cleanAbandoned(fileManager: FileManager = .default) -> Int {
        guard let folder = try? directory(fileManager),
              let records = try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return 0 }
        var cleaned = 0
        for record in records where record.pathExtension == "json" {
            let descriptor = open(record.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
            guard descriptor >= 0 else { continue }
            defer { close(descriptor) }
            guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { continue }
            guard let data = try? Data(contentsOf: record),
                  let entry = try? JSONDecoder().decode(Entry.self, from: data), Self.isValid(entry) else {
                // Anotación a medias: el temporal todavía no podía existir.
                try? fileManager.removeItem(at: record)
                continue
            }
            let temporary = URL(fileURLWithPath: entry.temporaryPath)
            guard fileManager.fileExists(atPath: temporary.deletingLastPathComponent().path) else { continue }
            if Self.exists(temporary) {
                if let restore = entry.restorePath, !Self.exists(URL(fileURLWithPath: restore)) {
                    // La sustitución no terminó: es la única copia y vuelve a su sitio.
                    try? fileManager.moveItem(at: temporary, to: URL(fileURLWithPath: restore))
                } else {
                    try? fileManager.removeItem(at: temporary)
                }
                guard !Self.exists(temporary) else { continue }
                cleaned += 1
            }
            try? fileManager.removeItem(at: record)
        }
        return cleaned
    }

    private static func isValid(_ entry: Entry) -> Bool {
        let temporary = URL(fileURLWithPath: entry.temporaryPath)
        let prefix = entry.restorePath == nil ? publishPrefix : backupPrefix
        let name = temporary.lastPathComponent
        guard entry.temporaryPath.hasPrefix("/"), name.hasPrefix(prefix),
              UUID(uuidString: String(name.dropFirst(prefix.count))) != nil else { return false }
        guard let restore = entry.restorePath else { return true }
        return URL(fileURLWithPath: restore).deletingLastPathComponent().path == temporary.deletingLastPathComponent().path
    }

    fileprivate static func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }
}
