import Foundation

/// El vídeo descargado no ha podido volver a su sitio: hay que repetir la descarga.
struct DownloadOriginRestorationError: LocalizedError {
    var errorDescription: String? {
        "No se ha podido guardar la procedencia ni recuperar el vídeo descargado. Vuelve a descargarlo."
    }
}

/// Sustituye un vídeo por su versión con procedencia, ya verificada, dentro de la carpeta
/// temporal de la descarga. Si falla, el original vuelve a su sitio.
struct DownloadOriginFileReplacement {
    let fileManager: FileManager

    func replace(_ file: URL, with temporary: URL) throws {
        let backup = file.deletingLastPathComponent()
            .appendingPathComponent(".zeuve-origin-backup-\(UUID().uuidString)")
        try fileManager.moveItem(at: file, to: backup)
        do {
            try fileManager.moveItem(at: temporary, to: file)
        } catch {
            let placementError = error
            do { try fileManager.moveItem(at: backup, to: file) }
            catch {
                if DownloadErrorClassifier.isDiskFull(placementError) || placementError is CancellationError { throw placementError }
                throw DownloadOriginRestorationError()
            }
            throw placementError
        }
        // El vídeo nuevo ya está verificado y colocado; la copia se borra también con la carpeta temporal.
        try? fileManager.removeItem(at: backup)
    }
}
