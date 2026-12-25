import Foundation
import ZEUVECore

public struct DownloadWorkspace: Sendable, Equatable {
    public let operationID: UUID
    public let root: URL
    public let download: URL
    public let temporary: URL
    public let metadata: URL
    private let marker: URL

    public init(operationID: UUID, baseDirectory: URL? = nil, fileManager: FileManager = .default) throws {
        let base = try baseDirectory ?? AppPaths.applicationSupport(fileManager: fileManager)
            .appendingPathComponent("Temporary/YouTube", isDirectory: true)
        let root = base.appendingPathComponent(operationID.uuidString, isDirectory: true)
        self.operationID = operationID
        self.root = root
        self.download = root.appendingPathComponent("download", isDirectory: true)
        self.temporary = root.appendingPathComponent("temporary", isDirectory: true)
        self.metadata = root.appendingPathComponent("metadata", isDirectory: true)
        self.marker = root.appendingPathComponent("operation.json")
        do {
            for directory in [root, download, temporary, metadata] {
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            let data = try JSONEncoder().encode(Marker(operationID: operationID, createdAt: Date()))
            try data.write(to: marker, options: .atomic)
        } catch {
            try? removeOwnedTree(at: root, fileManager: fileManager)
            throw error
        }
    }

    public func verify(fileManager: FileManager = .default) throws {
        let data = try Data(contentsOf: marker)
        let decoded = try JSONDecoder().decode(Marker.self, from: data)
        guard decoded.operationID == operationID,
              root.lastPathComponent == operationID.uuidString,
              download.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/") else {
            throw UniversalDownloaderError.invalidTemporaryWorkspace
        }
    }

    public func resetForRetry(fileManager: FileManager = .default) throws {
        try verify(fileManager: fileManager)
        for directory in [download, temporary, metadata] {
            guard fileManager.fileExists(atPath: directory.path) else {
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
                continue
            }
            for child in try fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: []
            ) {
                try removeOwnedTree(at: child, fileManager: fileManager)
            }
        }
    }

    public func clean(fileManager: FileManager = .default) throws {
        try verify(fileManager: fileManager)
        guard fileManager.fileExists(atPath: root.path) else { return }
        try removeOwnedTree(at: root, fileManager: fileManager)
    }

    private func removeOwnedTree(at url: URL, fileManager: FileManager) throws {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        if values.isDirectory == true && values.isSymbolicLink != true {
            for child in try fileManager.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: []
            ) {
                try removeOwnedTree(at: child, fileManager: fileManager)
            }
        }
        try fileManager.removeItem(at: url)
    }

    public static func abandoned(baseDirectory: URL, olderThan date: Date, fileManager: FileManager = .default) -> [URL] {
        guard let children = try? fileManager.contentsOfDirectory(at: baseDirectory, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) else { return [] }
        return children.filter { child in
            guard UUID(uuidString: child.lastPathComponent) != nil,
                  let values = try? child.resourceValues(forKeys: [.contentModificationDateKey]),
                  let modified = values.contentModificationDate,
                  modified < date,
                  fileManager.fileExists(atPath: child.appendingPathComponent("operation.json").path) else { return false }
            return true
        }
    }

    /// Borra las descargas temporales que dejó un cierre inesperado hace más de un día.
    public static func cleanAbandoned(baseDirectory: URL? = nil, now: Date = Date(), fileManager: FileManager = .default) {
        guard let base = baseDirectory ?? (try? AppPaths.applicationSupport(fileManager: fileManager)
            .appendingPathComponent("Temporary/YouTube", isDirectory: true)) else { return }
        for root in abandoned(baseDirectory: base, olderThan: now.addingTimeInterval(-86_400), fileManager: fileManager) {
            // Solo carpetas propias: el marcador debe coincidir con el nombre y no puede ser un enlace.
            guard let id = UUID(uuidString: root.lastPathComponent),
                  let values = try? root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  values.isDirectory == true, values.isSymbolicLink != true,
                  let data = try? Data(contentsOf: root.appendingPathComponent("operation.json")),
                  let marker = try? JSONDecoder().decode(Marker.self, from: data),
                  marker.operationID == id else { continue }
            try? fileManager.removeItem(at: root)
        }
    }

    private struct Marker: Codable { let operationID: UUID; let createdAt: Date }
}
