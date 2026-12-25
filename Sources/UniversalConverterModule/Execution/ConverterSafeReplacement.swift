import Foundation
import ZEUVECore

/// Sustitución segura compartida por archivos y carpetas de fotogramas.
enum ConverterSafeReplacement {
    typealias SystemReplacement = (_ destination: URL, _ replacement: URL, _ backupName: String) throws -> Void

    static func replace(
        _ destination: URL, with replacement: URL, fileManager: FileManager,
        system: SystemReplacement? = nil
    ) throws {
        let ticket = PublicationTemporaryRegistry.shared.reserve(
            in: destination.deletingLastPathComponent(), restoring: destination, fileManager: fileManager
        )
        defer { ticket.close(fileManager: fileManager) }
        let backup = ticket.url
        do {
            if let system {
                try system(destination, replacement, backup.lastPathComponent)
            } else {
                _ = try fileManager.replaceItemAt(
                    destination, withItemAt: replacement, backupItemName: backup.lastPathComponent, options: []
                )
            }
            try? fileManager.removeItem(at: backup)
        } catch {
            guard fileManager.fileExists(atPath: backup.path) else { throw error }
            if !fileManager.fileExists(atPath: destination.path) {
                try? fileManager.moveItem(at: backup, to: destination)
            }
            guard fileManager.fileExists(atPath: backup.path) else { throw error }
            // Queda oculta para Finder: hay que decir exactamente dónde está.
            throw UniversalConverterError.previousResultPreserved(backup.path, error.localizedDescription)
        }
    }
}
