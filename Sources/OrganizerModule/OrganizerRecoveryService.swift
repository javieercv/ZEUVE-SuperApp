import Foundation
#if SWIFT_PACKAGE
import ZEUVECore
import ZEUVEStorage
import ZEUVEOperations
#endif

/// Service API only. Callers supply the application's shared coordinator.
public final class OrganizerRecoveryService: @unchecked Sendable {
    private let journal: OrganizerJournalRepository
    private let coordinator: OperationCoordinator
    private let fileManager: FileManager

    public init(journal: OrganizerJournalRepository, coordinator: OperationCoordinator,
                fileManager: FileManager = .default) {
        self.journal = journal
        self.coordinator = coordinator
        self.fileManager = fileManager
    }

    public func abandonedOperations() throws -> [OrganizerRecoveryEntry] {
        var entries: [OrganizerRecoveryEntry] = []
        for id in try journal.ids() {
            do {
                let lease = try journal.acquire(id: id)
                defer { withExtendedLifetime(lease) {} }
                if let plan = try read(id) { entries.append(inspect(plan)) }
            } catch OrganizerJournalError.busy { continue }
        }
        return entries
    }

    public func detail(operationID: UUID) throws -> OrganizerRecoveryEntry? {
        let lease = try journal.acquire(id: operationID)
        defer { withExtendedLifetime(lease) {} }
        return try read(operationID).map(inspect)
    }

    public func restore(operationID: UUID, progress: OrganizerProgressHandler? = nil) async throws -> OrganizerRecoveryResult {
        let turn = try await coordinator.begin(moduleID: organizerModuleIdentifier, name: "Recuperando organización")
        do {
            let result = try await Task.detached { [self] in
                let lease = try journal.acquire(id: operationID)
                defer { withExtendedLifetime(lease) {} }
                guard let plan = try read(operationID) else {
                    return OrganizerRecoveryResult(restored: 0, alreadyInSource: 0, closed: true, files: [])
                }
                let engine = OrganizerRestorationEngine(fileManager: fileManager)
                var restored = 0
                var already = 0
                for (index, item) in plan.execution.operations.reversed().enumerated() {
                    let outcome = engine.restore(item, baseFolder: plan.execution.baseFolder)
                    if outcome == .restored { restored += 1 }
                    if outcome == .alreadyInSource { already += 1 }
                    progress?(.init(completed: index + 1, total: plan.execution.operations.count,
                                    phase: "Recuperando organización", currentItem: item.source.lastPathComponent))
                }
                engine.removeEmptyDirectories(plan.execution.createdDirectories, operationID: operationID,
                                              baseFolder: plan.execution.baseFolder,
                                              legacy: !OrganizerExecutor.tagsOwner(plan.execution.operations.map(\.identity)))
                let state = inspect(plan)
                let closed = state.files.allSatisfy { $0.state == .inSource }
                if closed { try journal.remove(id: operationID) }
                return OrganizerRecoveryResult(restored: restored, alreadyInSource: already, closed: closed, files: state.files)
            }.value
            try await coordinator.finish(id: turn)
            return result
        } catch {
            try? await coordinator.finish(id: turn)
            throw error
        }
    }

    /// Explicitly accept the current disposition. Pending or unverifiable items are
    /// retained in the normal history payload so later Undo can revalidate them.
    @discardableResult
    public func keepAsIs(operationID: UUID) async throws -> OperationHistoryRecord {
        let turn = try await coordinator.begin(moduleID: organizerModuleIdentifier, name: "Conservando organización")
        do {
            let record = try await Task.detached { [self] in
                let lease = try journal.acquire(id: operationID)
                defer { withExtendedLifetime(lease) {} }
                guard let plan = try read(operationID) else { throw OrganizerError.noHistoryRecord }
                let state = inspect(plan)
                let remaining = state.files.filter { $0.state != .inSource }.map(\.item)
                let original = plan.execution
                let execution = OrganizerExecutionResult(operationID: operationID, baseFolder: original.baseFolder,
                    moved: remaining.count, skipped: original.skipped + original.operations.count - remaining.count,
                    renamed: original.renamed, createdDirectories: original.createdDirectories,
                    operations: remaining, startedAt: original.startedAt, finishedAt: Date())
                let record = try OrganizerHistoryService.record(for: execution)
                try journal.finish(record: record)
                return record
            }.value
            try await coordinator.finish(id: turn)
            return record
        } catch {
            try? await coordinator.finish(id: turn)
            throw error
        }
    }

    private func read(_ id: UUID) throws -> OrganizerJournalPlan? {
        guard let record = try journal.record(id: id) else { return nil }
        let plan = try JSONDecoder().decode(OrganizerJournalPlan.self, from: record.payload)
        guard plan.execution.operationID == id, plan.execution.baseFolder.standardizedFileURL.path == record.baseFolder.standardizedFileURL.path else {
            throw OrganizerError.noHistoryRecord
        }
        return plan
    }

    private func inspect(_ plan: OrganizerJournalPlan) -> OrganizerRecoveryEntry {
        let engine = OrganizerRestorationEngine(fileManager: fileManager)
        return OrganizerRecoveryEntry(id: plan.execution.operationID, baseFolder: plan.execution.baseFolder,
            files: plan.execution.operations.map {
                OrganizerRecoveryFile(item: $0, state: engine.inspect($0, baseFolder: plan.execution.baseFolder))
            })
    }
}
