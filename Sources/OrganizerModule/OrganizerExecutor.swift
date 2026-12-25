import Foundation
#if SWIFT_PACKAGE
import ZEUVECore
import ZEUVEStorage
#endif

// FileManager's synchronous file operations may run on workers. This value has
// no mutable state; injected managers must obey the same thread-safety contract.
public struct OrganizerExecutor: @unchecked Sendable {
    private let fileManager: FileManager
    private let journal: OrganizerJournalRepository

    public init(journal: OrganizerJournalRepository, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        self.journal = journal
    }

    public func execute(
        plan: OrganizerPlan,
        selectedIDs: Set<UUID>? = nil,
        operationID: UUID = UUID(),
        progress: OrganizerProgressHandler? = nil,
        checkpoint: (@Sendable (OrganizerExecutionCheckpoint) -> Void)? = nil
    ) throws -> OrganizerExecutionResult {
        try executeJournaled(plan: plan, selectedIDs: selectedIDs, operationID: operationID,
                             progress: progress, checkpoint: checkpoint, finalize: nil)
    }

    func executeJournaled(
        plan: OrganizerPlan, selectedIDs: Set<UUID>?, operationID: UUID,
        progress: OrganizerProgressHandler?, checkpoint: (@Sendable (OrganizerExecutionCheckpoint) -> Void)?,
        finalize: ((OrganizerExecutionResult) -> Void)?
    ) throws -> OrganizerExecutionResult {
        let selected = plan.selectedOperations(selectedIDs)
        let startedAt = Date()
        let lease = try journal.acquire(id: operationID)
        defer { withExtendedLifetime(lease) {} }
        checkpoint?(.beforePlan)
        let identities = try preflight(selected, baseFolder: plan.baseFolder)
        let plannedDirectories = directoriesToCreate(selected, baseFolder: plan.baseFolder)
        let engine = OrganizerRestorationEngine(fileManager: fileManager)
        let tagsOwner = Self.tagsOwner(identities)
        let plannedItems = zip(selected, identities).map { operation, identity in
            OrganizerExecutionItem(source: operation.source, destination: operation.destination,
                                   destinationFingerprint: operation.sourceFingerprint, identity: identity)
        }
        let blueprint = OrganizerExecutionResult(operationID: operationID, baseFolder: plan.baseFolder,
            moved: selected.count, skipped: max(plan.operations.count - selected.count, 0),
            renamed: selected.filter(\.conflict).count, createdDirectories: plannedDirectories,
            operations: plannedItems, startedAt: startedAt, finishedAt: startedAt)
        do {
            try journal.savePlan(id: operationID, baseFolder: plan.baseFolder, createdAt: startedAt,
                                 payload: JSONEncoder().encode(OrganizerJournalPlan(execution: blueprint)))
        } catch { throw OrganizerJournalError.planNotSaved }
        checkpoint?(.planSaved)

        var createdDirectories = Set<URL>()
        var completed: [OrganizerExecutionItem] = []
        var moved: [OrganizerMoveOperation] = []

        do {
            for (index, operation) in selected.enumerated() {
                try Task.checkCancellation()
                let sourceAttributes = try fileManager.attributesOfItem(atPath: operation.source.path)
                guard engine.matches(plannedItems[index], attributes: sourceAttributes) else {
                    throw OrganizerError.planInvalidated(operation.source.lastPathComponent)
                }
                guard !fileManager.fileExists(atPath: operation.destination.path) else {
                    throw OrganizerError.destinationAppeared(operation.destination.lastPathComponent)
                }
                try engine.validatePath(operation.destination, baseFolder: plan.baseFolder)

                try createDirectoryTree(
                    operation.destination.deletingLastPathComponent(),
                    baseFolder: plan.baseFolder,
                    operationID: operationID,
                    tagsOwner: tagsOwner,
                    engine: engine,
                    created: &createdDirectories
                )
                try engine.move(
                    from: operation.source, to: operation.destination, baseFolder: plan.baseFolder
                )
                moved.append(operation)
                let fingerprint = try FileFingerprint.read(from: operation.destination, fileManager: fileManager)
                completed.append(
                    OrganizerExecutionItem(
                        source: operation.source,
                        destination: operation.destination,
                        destinationFingerprint: fingerprint,
                        identity: identities[index]
                    )
                )
                checkpoint?(.moved(index + 1))
                progress?(
                    OperationProgress(
                        completed: index + 1,
                        total: selected.count,
                        phase: "Organizando archivos",
                        currentItem: operation.source.lastPathComponent
                    )
                )
            }
        } catch {
            // Include the last moved file even if reading its destination fingerprint failed.
            let movedSources = Set(moved.map(\.source))
            let unrestored = plannedItems.reversed().filter { movedSources.contains($0.source) }.compactMap { item -> OrganizerUnrestoredItem? in
                let outcome = engine.restore(item, baseFolder: plan.baseFolder)
                return outcome == .restored || outcome == .alreadyInSource ? nil
                    : OrganizerUnrestoredItem(source: item.source, currentURL: item.destination)
            }
            engine.removeEmptyDirectories(Array(createdDirectories), operationID: operationID, baseFolder: plan.baseFolder, legacy: !tagsOwner)
            if !unrestored.isEmpty {
                throw OrganizerRollbackFailure(originalError: error, unrestored: unrestored)
            }
            try journal.remove(id: operationID)
            throw error
        }

        checkpoint?(.beforeHistory)
        let result = OrganizerExecutionResult(
            operationID: operationID,
            baseFolder: plan.baseFolder,
            moved: completed.count,
            skipped: max(plan.operations.count - selected.count, 0),
            renamed: selected.filter { $0.conflict }.count,
            createdDirectories: createdDirectories.sorted { $0.pathComponents.count < $1.pathComponents.count },
            operations: completed,
            startedAt: startedAt,
            finishedAt: Date()
        )
        finalize?(result)
        return result
    }

    static func tagsOwner(_ identities: [OrganizerFileIdentity?]) -> Bool {
        identities.allSatisfy { $0?.reliableInodes == true }
    }

    private func preflight(_ operations: [OrganizerMoveOperation], baseFolder: URL) throws -> [OrganizerFileIdentity] {
        let engine = OrganizerRestorationEngine(fileManager: fileManager)
        var volumes: [UInt64: OrganizerFileIdentity] = [:]
        var identities: [OrganizerFileIdentity] = []
        for operation in operations {
            try Task.checkCancellation()
            try engine.validatePath(operation.destination, baseFolder: baseFolder)
            try engine.validatePath(operation.source, baseFolder: baseFolder)
            let attributes = try fileManager.attributesOfItem(atPath: operation.source.path)
            guard engine.fingerprint(attributes) == operation.sourceFingerprint else {
                throw OrganizerError.planInvalidated(operation.source.lastPathComponent)
            }
            guard !fileManager.fileExists(atPath: operation.destination.path) else {
                throw OrganizerError.destinationAppeared(operation.destination.lastPathComponent)
            }
            identities.append(try engine.captureIdentity(operation.source, attributes: attributes, volumes: &volumes))
        }
        return identities
    }

    private func directoriesToCreate(_ operations: [OrganizerMoveOperation], baseFolder: URL) -> [URL] {
        var checked = Set<URL>()
        var missing = Set<URL>()
        for operation in operations {
            var folder = operation.destination.deletingLastPathComponent()
            while folder.path.hasPrefix(baseFolder.path + "/"), checked.insert(folder).inserted {
                if !fileManager.fileExists(atPath: folder.path) { missing.insert(folder) }
                folder.deleteLastPathComponent()
            }
        }
        return missing.sorted { $0.pathComponents.count < $1.pathComponents.count }
    }

    private func createDirectoryTree(_ directory: URL, baseFolder: URL, operationID: UUID, tagsOwner: Bool, engine: OrganizerRestorationEngine, created: inout Set<URL>) throws {
        var missing: [URL] = []
        var cursor = directory.standardizedFileURL
        let base = baseFolder.standardizedFileURL
        while cursor.path != base.path && cursor.path.hasPrefix(base.path + "/") {
            if fileManager.fileExists(atPath: cursor.path) { break }
            missing.append(cursor)
            let parent = cursor.deletingLastPathComponent()
            if parent.path == cursor.path { break }
            cursor = parent
        }
        for folder in missing.reversed() {
            try engine.createDirectory(folder, baseFolder: baseFolder, operationID: operationID, tagsOwner: tagsOwner)
            created.insert(folder)
        }
    }

}

public enum OrganizerExecutionCheckpoint: Sendable {
    case beforePlan, planSaved, moved(Int), beforeHistory
}
