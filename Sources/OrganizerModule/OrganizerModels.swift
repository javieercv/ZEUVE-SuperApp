import Foundation
#if SWIFT_PACKAGE
import ZEUVECore
#endif

public let organizerModuleIdentifier = "com.zeuve.organizer"
public let organizerRelatedFolder = "Relacionados"
public let organizerNoExtensionFolder = "SIN_EXTENSION"

public enum OrganizationLevel: String, Codable, CaseIterable, Sendable, Hashable {
    case simple
    case detailed

    public var displayName: String {
        switch self {
        case .simple: return "Simple"
        case .detailed: return "Detallado"
        }
    }
}

public enum ConflictPolicy: String, Codable, CaseIterable, Sendable, Hashable {
    case rename
    case skip
    case resolve

    public var displayName: String {
        switch self {
        case .rename: return "Renombrar automáticamente"
        case .skip: return "Omitir"
        case .resolve: return "Revisar conflictos"
        }
    }
}

public struct ExtensionRule: Codable, Sendable, Equatable {
    public let category: String
    public let formatFolder: String

    public init(category: String, formatFolder: String) {
        self.category = category
        self.formatFolder = formatFolder
    }
}

public struct OrganizerOptions: Codable, Sendable, Equatable {
    public var recursive: Bool
    public var organizationLevel: OrganizationLevel
    public var keepRelated: Bool
    public var conflictPolicy: ConflictPolicy
    public var includeHidden: Bool
    public var customRules: [String: ExtensionRule]

    public init(
        recursive: Bool = false,
        organizationLevel: OrganizationLevel = .detailed,
        keepRelated: Bool = true,
        conflictPolicy: ConflictPolicy = .rename,
        includeHidden: Bool = false,
        customRules: [String: ExtensionRule] = [:]
    ) {
        self.recursive = recursive
        self.organizationLevel = organizationLevel
        self.keepRelated = keepRelated
        self.conflictPolicy = conflictPolicy
        self.includeHidden = includeHidden
        self.customRules = customRules
    }
}

public struct OrganizerIgnoredItem: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let url: URL
    public let reason: String

    public init(id: UUID = UUID(), url: URL, reason: String) {
        self.id = id
        self.url = url
        self.reason = reason
    }
}

public struct OrganizerMoveOperation: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let source: URL
    public let destination: URL
    public let reason: String
    public let category: String
    public let formatFolder: String
    public let groupKey: String?
    public let conflict: Bool
    public let sourceFingerprint: FileFingerprint

    public init(
        id: UUID = UUID(),
        source: URL,
        destination: URL,
        reason: String,
        category: String,
        formatFolder: String,
        groupKey: String?,
        conflict: Bool,
        sourceFingerprint: FileFingerprint
    ) {
        self.id = id
        self.source = source
        self.destination = destination
        self.reason = reason
        self.category = category
        self.formatFolder = formatFolder
        self.groupKey = groupKey
        self.conflict = conflict
        self.sourceFingerprint = sourceFingerprint
    }
}

public struct OrganizerPlanSummary: Codable, Sendable, Equatable {
    public let files: Int
    public let categories: [String: Int]
    public let formats: [String: [String: Int]]
    public let foldersToCreate: Int
    public let relatedGroups: Int
    public let conflicts: Int
    public let ignored: Int
    public let subfolders: Int
}

/// Instantánea de carpetas calculada una sola vez al construir o recuperar el plan.
struct OrganizerDirectorySnapshot: Codable, Sendable, Equatable {
    let missingByOperation: [UUID: [String]]

    init(baseFolder: URL, operations: [OrganizerMoveOperation], fileManager: FileManager, caseSensitive: Bool) {
        var exists: [String: Bool] = [:]
        var missing: [UUID: [String]] = [:]
        let baseKey = OrganizerPlan.pathKey(baseFolder, caseSensitive: caseSensitive)
        for operation in operations {
            var paths: [String] = []
            var parent = operation.destination.deletingLastPathComponent()
            while parent.path.hasPrefix(baseFolder.path + "/") {
                let key = OrganizerPlan.pathKey(parent, caseSensitive: caseSensitive)
                if key == baseKey { break }
                let found: Bool
                if let cached = exists[key] { found = cached }
                else {
                    found = fileManager.fileExists(atPath: parent.path)
                    exists[key] = found
                }
                if !found { paths.append(key) }
                parent.deleteLastPathComponent()
            }
            missing[operation.id] = paths
        }
        missingByOperation = missing
    }
}

public struct OrganizerPlan: Codable, Sendable, Equatable {
    public let baseFolder: URL
    public let operations: [OrganizerMoveOperation]
    public let ignored: [OrganizerIgnoredItem]
    public let options: OrganizerOptions
    public let subfolderCount: Int
    public let generatedAt: Date
    private let directorySnapshot: OrganizerDirectorySnapshot

    public init(
        baseFolder: URL,
        operations: [OrganizerMoveOperation],
        ignored: [OrganizerIgnoredItem],
        options: OrganizerOptions,
        subfolderCount: Int,
        generatedAt: Date = Date(),
        fileManager: FileManager = .default,
        caseSensitiveNames: Bool = false
    ) {
        self.baseFolder = baseFolder
        self.operations = operations
        self.ignored = ignored
        self.options = options
        self.subfolderCount = subfolderCount
        self.generatedAt = generatedAt
        self.directorySnapshot = OrganizerDirectorySnapshot(
            baseFolder: baseFolder, operations: operations, fileManager: fileManager, caseSensitive: caseSensitiveNames
        )
    }

    private enum CodingKeys: String, CodingKey {
        case baseFolder, operations, ignored, options, subfolderCount, generatedAt, directorySnapshot
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        baseFolder = try values.decode(URL.self, forKey: .baseFolder)
        operations = try values.decode([OrganizerMoveOperation].self, forKey: .operations)
        ignored = try values.decode([OrganizerIgnoredItem].self, forKey: .ignored)
        options = try values.decode(OrganizerOptions.self, forKey: .options)
        subfolderCount = try values.decode(Int.self, forKey: .subfolderCount)
        generatedAt = try values.decode(Date.self, forKey: .generatedAt)
        // Los planes antiguos no guardaban esta instantánea. Se recupera en su construcción,
        // nunca desde summary ni desde un renderizado de SwiftUI.
        directorySnapshot = try values.decodeIfPresent(OrganizerDirectorySnapshot.self, forKey: .directorySnapshot)
            ?? OrganizerDirectorySnapshot(
                baseFolder: baseFolder, operations: operations, fileManager: .default,
                caseSensitive: (try? baseFolder.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]))?.volumeSupportsCaseSensitiveNames ?? false
            )
    }

    static func pathKey(_ url: URL, caseSensitive: Bool) -> String {
        let path = url.standardizedFileURL.path.precomposedStringWithCanonicalMapping
        return caseSensitive ? path : path.lowercased()
    }

    public func selectedOperations(_ selectedIDs: Set<UUID>? = nil) -> [OrganizerMoveOperation] {
        guard let selectedIDs else { return operations }
        return operations.filter { selectedIDs.contains($0.id) }
    }

    public func summary(selectedIDs: Set<UUID>? = nil, fileManager _: FileManager = .default) -> OrganizerPlanSummary {
        let selected = selectedOperations(selectedIDs)
        var categories: [String: Int] = [:]
        var formats: [String: [String: Int]] = [:]
        var groups = Set<String>()
        var directories = Set<String>()
        for operation in selected {
            categories[operation.category, default: 0] += 1
            formats[operation.category, default: [:]][operation.formatFolder, default: 0] += 1
            if let groupKey = operation.groupKey { groups.insert(groupKey.lowercased()) }
            directories.formUnion(directorySnapshot.missingByOperation[operation.id] ?? [])
        }
        return OrganizerPlanSummary(
            files: selected.count,
            categories: categories,
            formats: formats,
            foldersToCreate: directories.count,
            relatedGroups: groups.count,
            conflicts: selected.filter(\.conflict).count,
            ignored: ignored.count,
            subfolders: subfolderCount
        )
    }
}

public struct OrganizerExecutionItem: Codable, Sendable, Equatable {
    public let source: URL
    public let destination: URL
    public let destinationFingerprint: FileFingerprint
    public let identity: OrganizerFileIdentity?

    public init(source: URL, destination: URL, destinationFingerprint: FileFingerprint,
                identity: OrganizerFileIdentity? = nil) {
        self.source = source
        self.destination = destination
        self.destinationFingerprint = destinationFingerprint
        self.identity = identity
    }
}

public struct OrganizerExecutionResult: Codable, Sendable, Equatable {
    public let operationID: UUID
    public let baseFolder: URL
    public let moved: Int
    public let skipped: Int
    public let renamed: Int
    public let createdDirectories: [URL]
    public let operations: [OrganizerExecutionItem]
    public let startedAt: Date
    public let finishedAt: Date
}

public struct OrganizerUndoResult: Codable, Sendable, Equatable {
    public let restored: Int
    public let skipped: Int
    public let status: OperationStatus
    public let details: [String]
    public let items: [OrganizerRestorationItem]
    public let movedThisAttempt: Int

    public var undoAvailable: Bool { items.contains { $0.outcome.isRetryable } }
}

public struct OrganizerHistoryPayload: Codable, Sendable, Equatable {
    public let execution: OrganizerExecutionResult
    public let undoDetails: [String]
    public let undoItems: [OrganizerRestorationItem]?
    /// Solo en organizaciones que no terminaron y se devolvieron enteras a su sitio.
    public let interruption: Interruption?

    public struct Interruption: Codable, Sendable, Equatable {
        public let selected: Int
        public let reason: String?
    }

    public init(execution: OrganizerExecutionResult, undoDetails: [String] = [], undoItems: [OrganizerRestorationItem]? = nil,
                interruption: Interruption? = nil) {
        self.interruption = interruption
        self.execution = execution
        self.undoDetails = undoDetails
        self.undoItems = undoItems
    }
}

public struct OrganizerUnrestoredItem: Sendable, Equatable {
    public let source: URL
    public let currentURL: URL
}

public struct OrganizerRollbackFailure: LocalizedError {
    public let originalError: any Error
    public let unrestored: [OrganizerUnrestoredItem]

    public var errorDescription: String? {
        let locations = unrestored.prefix(5).map { "• \($0.currentURL.path)" }.joined(separator: "\n")
        let extra = unrestored.count > 5 ? "\nSe muestran 5 de \(unrestored.count) archivos." : ""
        let message = unrestored.count == 1
            ? "No se ha podido devolver 1 archivo a su origen."
            : "No se han podido devolver \(unrestored.count) archivos a su origen."
        return message + " Revisa estas ubicaciones antes de volver a organizar:\n"
            + locations + extra + "\nCausa original: " + originalError.localizedDescription
    }
}

public enum OrganizerError: LocalizedError, Equatable {
    case folderDoesNotExist
    case selectionIsNotFolder
    case unsafeSystemLocation(String)
    case insufficientPermissions
    case planInvalidated(String)
    case destinationAppeared(String)
    case noHistoryRecord
    case undoUnavailable
    case invalidManifest
    case invalidCustomRule(String)

    public var errorDescription: String? {
        switch self {
        case .folderDoesNotExist: return "La carpeta seleccionada no existe."
        case .selectionIsNotFolder: return "La selección no es una carpeta."
        case .unsafeSystemLocation(let path): return "Esta carpeta personal o del sistema no se puede organizar de forma segura: \(path)."
        case .insufficientPermissions: return "No hay permisos suficientes para leer y modificar esta carpeta."
        case .planInvalidated(let name): return "El archivo \(name) ha cambiado desde la vista previa. Vuelve a analizar la carpeta."
        case .destinationAppeared(let name): return "Ha aparecido un archivo en el destino previsto para \(name). No se ha sobrescrito nada."
        case .noHistoryRecord: return "No se encuentra la operación en el historial."
        case .undoUnavailable: return "Esta operación ya no se puede deshacer."
        case .invalidManifest: return "No se ha podido cargar el manifiesto del organizador."
        case .invalidCustomRule(let detail): return "La regla personalizada no es válida: \(detail)."
        }
    }
}

/// Volume metadata is captured once per volume, with each file retaining its own identity.
public struct OrganizerFileIdentity: Codable, Sendable, Equatable {
    public let inode: UInt64
    public let device: UInt64
    public let volumeUUID: String?
    public let volumeRoot: URL
    public let reliableInodes: Bool
}

public struct OrganizerJournalPlan: Codable, Sendable, Equatable {
    public let execution: OrganizerExecutionResult
}

public enum OrganizerFileState: String, Codable, Sendable {
    case inSource, restorable, conflict, missing, volumeUnavailable, permissionDenied, uncertainIdentity, modified
}

public enum OrganizerRestorationOutcome: String, Codable, Sendable {
    case restored, alreadyInSource, retryableConflict, modified, missing, volumeUnavailable, permissionDenied

    public var isRetryable: Bool {
        switch self {
        case .restored, .alreadyInSource, .modified, .missing: return false
        case .retryableConflict, .volumeUnavailable, .permissionDenied: return true
        }
    }
}

public struct OrganizerRestorationItem: Codable, Sendable, Equatable {
    public let source: URL
    public let destination: URL
    public let outcome: OrganizerRestorationOutcome
}

public struct OrganizerRecoveryFile: Sendable, Equatable {
    public let item: OrganizerExecutionItem
    public let state: OrganizerFileState
}

public struct OrganizerRecoveryEntry: Sendable, Identifiable {
    public let id: UUID
    public let baseFolder: URL
    public let files: [OrganizerRecoveryFile]
    public var inSource: Int { files.filter { $0.state == .inSource }.count }
    public var moved: Int { files.filter { $0.state == .restorable }.count }
    public var conflicts: Int { files.filter { $0.state == .conflict }.count }
    public var unverifiable: Int { files.count - inSource - moved - conflicts }
}

public struct OrganizerRecoveryResult: Sendable {
    public let restored: Int
    public let alreadyInSource: Int
    public let closed: Bool
    public let files: [OrganizerRecoveryFile]
}

public struct OrganizerUndoPersistenceFailure: LocalizedError {
    public let result: OrganizerUndoResult
    public var errorDescription: String? {
        "La restauración ha terminado, pero no se ha podido guardar su estado en el historial. Puedes reintentar Deshacer; los archivos ya restaurados se reconocerán en su sitio."
    }
}

public struct OrganizerExecutionReceipt: Sendable {
    public let execution: OrganizerExecutionResult
    public let historyError: (any Error)?
    public var historySaved: Bool { historyError == nil }
}
