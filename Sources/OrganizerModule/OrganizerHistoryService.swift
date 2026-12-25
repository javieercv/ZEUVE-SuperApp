import Foundation
#if SWIFT_PACKAGE
import ZEUVECore
import ZEUVEStorage
#endif

public struct OrganizerHistoryEntry: Sendable, Equatable, Identifiable {
    public let record: OperationHistoryRecord
    public let summary: OperationHistorySummary
    public var id: UUID { record.id }
    public var baseFolder: URL { summary.outputFolder ?? URL(fileURLWithPath: record.baseFolder ?? "/") }
}

public final class OrganizerHistoryService: @unchecked Sendable {
    private let repository: HistoryRepository
    private let fileManager: FileManager

    public init(repository: HistoryRepository, fileManager: FileManager = .default) {
        self.repository = repository
        self.fileManager = fileManager
    }

    public func journalRepository() throws -> OrganizerJournalRepository { try repository.journalRepository() }

    /// Production entry point: retain the kernel lock through the history commit.
    /// A secondary history failure leaves the plan durable and returns a receipt.
    public func execute(
        plan: OrganizerPlan, selectedIDs: Set<UUID>? = nil, operationID: UUID = UUID(),
        fileManager: FileManager = .default, progress: OrganizerProgressHandler? = nil,
        checkpoint: (@Sendable (OrganizerExecutionCheckpoint) -> Void)? = nil
    ) throws -> OrganizerExecutionReceipt {
        let journal = try journalRepository()
        var historyError: (any Error)?
        let execution = try OrganizerExecutor(journal: journal, fileManager: fileManager).executeJournaled(
            plan: plan, selectedIDs: selectedIDs, operationID: operationID, progress: progress, checkpoint: checkpoint,
            finalize: { result in
                do { try journal.finish(record: Self.record(for: result)) }
                catch { historyError = error }
            })
        return OrganizerExecutionReceipt(execution: execution, historyError: historyError)
    }

    @discardableResult
    public func save(_ execution: OrganizerExecutionResult) throws -> OperationHistoryRecord {
        let journal = try journalRepository()
        let lease = try journal.acquire(id: execution.operationID)
        defer { withExtendedLifetime(lease) {} }
        if let existing = try repository.record(id: execution.operationID) {
            guard existing.moduleID == organizerModuleIdentifier, existing.kind == "organize" else {
                throw OrganizerError.noHistoryRecord
            }
            return existing
        }
        guard try journal.record(id: execution.operationID) != nil else { throw OrganizerError.noHistoryRecord }
        let record = try Self.record(for: execution)
        try journal.finish(record: record)
        return record
    }

    public static func summary(_ payload: OrganizerHistoryPayload) -> OperationHistorySummary {
        let execution = payload.execution
        if let interruption = payload.interruption {
            return OperationHistorySummary(title: execution.baseFolder.lastPathComponent,
                subtitle: "Los archivos siguen en su sitio original",
                details: interruption.reason.map { ["Causa: \($0)"] } ?? [], outputFolder: execution.baseFolder,
                outcome: interruption.reason == nil
                    ? .init(succeeded: 0, unprocessed: interruption.selected)
                    : .init(succeeded: 0, failed: interruption.selected))
        }
        return OperationHistorySummary(title: execution.baseFolder.lastPathComponent,
            subtitle: SpanishCount.text(execution.moved, "archivo organizado", "archivos organizados"), details: Array(payload.undoDetails.prefix(5)),
            outputFolder: execution.baseFolder,
            counts: ["moved": execution.moved, "skipped": execution.skipped, "renamed": execution.renamed,
                     "folders": execution.createdDirectories.count, "undoIssues": payload.undoDetails.count],
            outcome: .init(succeeded: execution.moved, skipped: execution.skipped))
    }

    /// Deja constancia de una organización que falló o se canceló sin mover nada al final.
    /// Si quedaron archivos fuera de su sitio manda el diario de recuperación, no este registro.
    public func saveInterrupted(id: UUID, baseFolder: URL, selected: Int, startedAt: Date, reason: String?) throws {
        let journal = try journalRepository()
        let lease = try journal.acquire(id: id)
        defer { withExtendedLifetime(lease) {} }
        guard try repository.record(id: id) == nil, try journal.record(id: id) == nil else { return }
        let payload = OrganizerHistoryPayload(
            execution: .init(operationID: id, baseFolder: baseFolder, moved: 0, skipped: 0, renamed: 0,
                             createdDirectories: [], operations: [], startedAt: startedAt, finishedAt: Date()),
            interruption: .init(selected: selected, reason: reason))
        try repository.add(OperationHistoryRecord(id: id, moduleID: organizerModuleIdentifier, kind: "organize",
            baseFolder: baseFolder.path, status: reason == nil ? .cancelled : .failed, undoAvailable: false,
            payload: try JSONEncoder().encode(payload), summary: Self.summary(payload)))
    }

    static func record(for execution: OrganizerExecutionResult) throws -> OperationHistoryRecord {
        let payload = OrganizerHistoryPayload(execution: execution)
        return OperationHistoryRecord(id: execution.operationID, moduleID: organizerModuleIdentifier,
            kind: "organize", baseFolder: execution.baseFolder.path, createdAt: execution.finishedAt,
            status: .completed, undoAvailable: !execution.operations.isEmpty,
            payload: try JSONEncoder().encode(payload), summary: summary(payload))
    }

    public func entries(limit: Int = 100) throws -> [OrganizerHistoryEntry] {
        try repository.summaries(moduleID: organizerModuleIdentifier, limit: limit) { record in
            Self.summary(try JSONDecoder().decode(OrganizerHistoryPayload.self, from: record.payload))
        }.compactMap { record in
            guard let summary = record.summary else { return nil }
            return OrganizerHistoryEntry(record: record, summary: summary)
        }
    }

    public func detail(recordID: UUID) throws -> OrganizerHistoryPayload {
        let record = try organizerRecord(recordID)
        return try JSONDecoder().decode(OrganizerHistoryPayload.self, from: record.payload)
    }

    /// Explicit, per-ID probe for legacy records that incorrectly disabled Undo.
    /// Never runs as a side effect of listing history.
    public func hasRecoverableItems(recordID: UUID) throws -> Bool {
        let journal = try journalRepository()
        let lease = try journal.acquire(id: recordID)
        defer { withExtendedLifetime(lease) {} }
        let payload = try detail(recordID: recordID)
        let engine = OrganizerRestorationEngine(fileManager: fileManager)
        return payload.execution.operations.contains {
            switch engine.inspect($0, baseFolder: payload.execution.baseFolder) {
            case .restorable, .conflict, .volumeUnavailable, .permissionDenied: return true
            default: return false
            }
        }
    }

    @discardableResult
    public func revalidateUndo(recordID: UUID) throws -> Bool {
        let journal = try journalRepository()
        let lease = try journal.acquire(id: recordID)
        defer { withExtendedLifetime(lease) {} }
        let record = try organizerRecord(recordID)
        let payload = try JSONDecoder().decode(OrganizerHistoryPayload.self, from: record.payload)
        let engine = OrganizerRestorationEngine(fileManager: fileManager)
        let available = payload.execution.operations.contains {
            switch engine.inspect($0, baseFolder: payload.execution.baseFolder) {
            case .restorable, .conflict, .volumeUnavailable, .permissionDenied: return true
            default: return false
            }
        }
        // Clear legacy terminal outcomes only on this explicit revalidation.
        let updated = OrganizerHistoryPayload(execution: payload.execution, undoDetails: payload.undoDetails)
        try repository.updateUndoState(id: recordID, status: record.status, undoAvailable: available,
                                       payload: JSONEncoder().encode(updated), summary: Self.summary(updated))
        return available
    }

    public func undo(recordID: UUID, progress: OrganizerProgressHandler? = nil) throws -> OrganizerUndoResult {
        let journal = try journalRepository()
        let lease = try journal.acquire(id: recordID)
        defer { withExtendedLifetime(lease) {} }
        let record = try organizerRecord(recordID)
        guard record.undoAvailable else { throw OrganizerError.undoUnavailable }
        let payload = try JSONDecoder().decode(OrganizerHistoryPayload.self, from: record.payload)
        let engine = OrganizerRestorationEngine(fileManager: fileManager)
        let previous = Dictionary((payload.undoItems ?? []).map { ($0.source, $0) }, uniquingKeysWith: { first, _ in first })
        var outcomes: [OrganizerRestorationItem] = []
        var restored = 0
        var skipped = 0
        var moved = 0
        for (index, item) in payload.execution.operations.reversed().enumerated() {
            // Successfully saved completions need no new attempt. After SIGKILL or
            // failed persistence there is no saved completion: in-source counts restored.
            if let previous = previous[item.source],
               previous.outcome == .restored || previous.outcome == .alreadyInSource {
                outcomes.append(previous)
            } else {
                let outcome = engine.restore(item, baseFolder: payload.execution.baseFolder)
                outcomes.append(.init(source: item.source, destination: item.destination, outcome: outcome))
                if outcome == .restored || outcome == .alreadyInSource { restored += 1 }
                else { skipped += 1 }
                if outcome == .restored { moved += 1 }
            }
            progress?(.init(completed: index + 1, total: payload.execution.operations.count,
                            phase: "Deshaciendo organización", currentItem: item.source.lastPathComponent))
        }
        engine.removeEmptyDirectories(payload.execution.createdDirectories, operationID: recordID,
            baseFolder: payload.execution.baseFolder, legacy: !OrganizerExecutor.tagsOwner(payload.execution.operations.map(\.identity)))
        let details = outcomes.compactMap(Self.message)
        let complete = outcomes.allSatisfy { $0.outcome == .restored || $0.outcome == .alreadyInSource }
        let anyRestored = outcomes.contains { $0.outcome == .restored || $0.outcome == .alreadyInSource }
        let status: OperationStatus = complete ? .undone : (anyRestored ? .partiallyUndone : .undoUnavailable)
        let result = OrganizerUndoResult(restored: restored, skipped: skipped, status: status, details: details,
                                         items: outcomes, movedThisAttempt: moved)
        let updated = OrganizerHistoryPayload(execution: payload.execution, undoDetails: details, undoItems: outcomes)
        do {
            try repository.updateUndoState(id: recordID, status: status, undoAvailable: result.undoAvailable,
                payload: JSONEncoder().encode(updated), summary: Self.summary(updated))
        } catch { throw OrganizerUndoPersistenceFailure(result: result) }
        return result
    }

    public func undoLatest(baseFolder: URL) throws -> OrganizerUndoResult {
        guard let record = try repository.latestUndoable(moduleID: organizerModuleIdentifier,
            baseFolder: baseFolder.standardizedFileURL.path) else { throw OrganizerError.noHistoryRecord }
        return try undo(recordID: record.id)
    }

    private func organizerRecord(_ id: UUID) throws -> OperationHistoryRecord {
        guard let record = try repository.record(id: id), record.moduleID == organizerModuleIdentifier,
              record.kind == "organize" else { throw OrganizerError.noHistoryRecord }
        return record
    }

    private static func message(_ item: OrganizerRestorationItem) -> String? {
        switch item.outcome {
        case .restored, .alreadyInSource: return nil
        case .retryableConflict: return "Ya existe un archivo en la ubicación original: \(item.source.lastPathComponent)"
        case .modified: return "El archivo fue modificado después de organizarlo: \(item.destination.lastPathComponent)"
        case .missing: return "No encontrado en destino: \(item.destination.lastPathComponent)"
        case .volumeUnavailable: return "Volumen no disponible: \(item.destination.lastPathComponent)"
        case .permissionDenied: return "No se pudo restaurar \(item.destination.lastPathComponent): No hay permisos suficientes."
        }
    }
}
