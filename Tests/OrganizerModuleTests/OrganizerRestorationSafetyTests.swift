import Foundation
import XCTest
import Darwin
import ZEUVECore
import ZEUVEStorage
import ZEUVEOperations
@testable import OrganizerModule

final class OrganizerRestorationSafetyTests: OrganizerTestCase {
    private func setupExecution(count: Int = 1) throws -> (SQLiteDatabase, HistoryRepository, OrganizerJournalRepository, OrganizerExecutionResult) {
        let folder = root.appendingPathComponent("files")
        for i in 0..<count { try write("files/\(i).pdf", contents: "synthetic-\(i)") }
        let db = try SQLiteDatabase(url: root.appendingPathComponent("history.sqlite"))
        let repo = try HistoryRepository(database: db)
        let journal = try repo.journalRepository()
        let result = try OrganizerExecutor(journal: journal).execute(plan: OrganizerPlanner().buildPlan(folder: folder))
        return (db, repo, journal, result)
    }

    func testMissingVolumeAndPermissionsRemainRetryable() throws {
        let (_, repo, _, result) = try setupExecution()
        let history = OrganizerHistoryService(repository: repo)
        try history.save(result)
        let item = result.operations[0]
        let identity = try XCTUnwrap(item.identity)
        let absent = OrganizerFileIdentity(inode: identity.inode, device: identity.device,
            volumeUUID: "unmounted-fixture", volumeRoot: root.appendingPathComponent("unmounted"), reliableInodes: true)
        let unavailable = replacing(result, item: .init(source: item.source, destination: item.destination,
            destinationFingerprint: item.destinationFingerprint, identity: absent))
        try repo.updateUndoState(id: result.operationID, status: .completed, undoAvailable: true,
            payload: JSONEncoder().encode(OrganizerHistoryPayload(execution: unavailable)))
        let volume = try history.undo(recordID: result.operationID)
        XCTAssertEqual(volume.items[0].outcome, .volumeUnavailable)
        XCTAssertTrue(volume.undoAvailable)
        XCTAssertTrue(try XCTUnwrap(repo.record(id: result.operationID)).undoAvailable)
        try repo.updateUndoState(id: result.operationID, status: .completed, undoAvailable: true,
            payload: JSONEncoder().encode(OrganizerHistoryPayload(execution: result)))
        guard geteuid() != 0 else { throw XCTSkip("Los permisos POSIX no deniegan acceso al usuario root") }
        let parent = item.destination.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: parent.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: parent.path) }
        let denied = try history.undo(recordID: result.operationID)
        XCTAssertEqual(denied.items[0].outcome, .permissionDenied)
        XCTAssertTrue(denied.undoAvailable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: parent.path)
        XCTAssertEqual(try history.undo(recordID: result.operationID).restored, 1)
    }

    func testUnreliableInodeIsOnlySupportingEvidence() throws {
        let (_, _, _, result) = try setupExecution()
        let item = result.operations[0]
        let identity = try XCTUnwrap(item.identity)
        let advisory = OrganizerFileIdentity(inode: identity.inode + 1, device: identity.device,
            volumeUUID: identity.volumeUUID, volumeRoot: identity.volumeRoot, reliableInodes: false)
        let strict = OrganizerFileIdentity(inode: identity.inode + 1, device: identity.device,
            volumeUUID: identity.volumeUUID, volumeRoot: identity.volumeRoot, reliableInodes: true)
        let engine = OrganizerRestorationEngine(fileManager: .default)
        XCTAssertEqual(engine.inspect(.init(source: item.source, destination: item.destination,
            destinationFingerprint: item.destinationFingerprint, identity: advisory), baseFolder: result.baseFolder), .restorable)
        XCTAssertEqual(engine.inspect(.init(source: item.source, destination: item.destination,
            destinationFingerprint: item.destinationFingerprint, identity: strict), baseFolder: result.baseFolder), .uncertainIdentity)
    }

    func testRecoveryThousandFilesFiftyConflictsMoves950ThenExactly50() async throws {
        let (_, _, journal, result) = try setupExecution(count: 1_000)
        for item in result.operations.prefix(50) { try Data("foreign".utf8).write(to: item.source) }
        let recovery = OrganizerRecoveryService(journal: journal, coordinator: OperationCoordinator())
        let first = try await recovery.restore(operationID: result.operationID)
        XCTAssertEqual(first.restored, 950)
        XCTAssertFalse(first.closed)
        XCTAssertEqual(try recovery.detail(operationID: result.operationID)?.conflicts, 50)
        for item in result.operations.prefix(50) {
            XCTAssertEqual(try String(contentsOf: item.source, encoding: .utf8), "foreign")
            try FileManager.default.removeItem(at: item.source)
        }
        let second = try await recovery.restore(operationID: result.operationID)
        XCTAssertEqual(second.restored, 50)
        XCTAssertEqual(second.alreadyInSource, 950)
        XCTAssertTrue(second.closed)
        let third = try await recovery.restore(operationID: result.operationID)
        XCTAssertEqual(third.restored, 0)
        for (index, item) in result.operations.enumerated() {
            // Names, inodes and exact content survive both retries.
            XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: item.source.path)[.systemFileNumber] as? NSNumber)?.uint64Value, item.identity?.inode)
            XCTAssertTrue(try String(contentsOf: item.source, encoding: .utf8).hasPrefix("synthetic-"), "\(index)")
        }
    }

    func testRestorationRejectsSubstitutedSymlinkAndKeepsForeignEmptyDirectory() async throws {
        let source = try write("files/sub/a.pdf", contents: "original")
        let outside = root.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let db = try SQLiteDatabase(url: root.appendingPathComponent("history.sqlite"))
        let repo = try HistoryRepository(database: db)
        let journal = try repo.journalRepository()
        let plan = try OrganizerPlanner().buildPlan(folder: root.appendingPathComponent("files"), options: .init(recursive: true))
        let execution = try OrganizerExecutor(journal: journal).execute(plan: plan)
        let parent = source.deletingLastPathComponent()
        try FileManager.default.removeItem(at: parent)
        try FileManager.default.createSymbolicLink(at: parent, withDestinationURL: outside)
        let recovery = OrganizerRecoveryService(journal: journal, coordinator: OperationCoordinator())
        let blocked = try await recovery.restore(operationID: execution.operationID)
        XCTAssertEqual(blocked.restored, 0)
        XCTAssertFalse(blocked.closed)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: outside.path).isEmpty)
        try FileManager.default.removeItem(at: parent)
        // Replace the operation's empty format directory with a foreign one.
        let format = execution.operations[0].destination.deletingLastPathComponent()
        let foreign = format.deletingLastPathComponent().appendingPathComponent("foreign-empty")
        try FileManager.default.createDirectory(at: foreign, withIntermediateDirectories: true)
        let done = try await recovery.restore(operationID: execution.operationID)
        XCTAssertEqual(done.restored, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: foreign.path))
        XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), "original")
    }

    func testRollbackKeepsJournalOnlyWhenIncomplete() async throws {
        for conflict in [false, true] {
            let folder = root.appendingPathComponent("files-\(conflict)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for i in 0..<3 { try Data("fixture".utf8).write(to: folder.appendingPathComponent("\(i).pdf")) }
            let db = try SQLiteDatabase(url: root.appendingPathComponent("db-\(conflict).sqlite"))
            let journal = try OrganizerJournalRepository(database: db)
            let plan = try OrganizerPlanner().buildPlan(folder: folder)
            let executor = OrganizerExecutor(journal: journal)
            let id = UUID()
            let task = Task.detached {
                try executor.execute(plan: plan, operationID: id, progress: { update in
                    if update.completed == 1 {
                        if conflict { try? Data("foreign".utf8).write(to: plan.operations[0].source) }
                        withUnsafeCurrentTask { $0?.cancel() }
                    }
                })
            }
            do { _ = try await task.value; XCTFail("Debe cancelar") }
            catch {
                XCTAssertEqual(error is OrganizerRollbackFailure, conflict)
                XCTAssertEqual(try journal.record(id: id) != nil, conflict)
            }
        }
    }

    private func replacing(_ result: OrganizerExecutionResult, item: OrganizerExecutionItem) -> OrganizerExecutionResult {
        .init(operationID: result.operationID, baseFolder: result.baseFolder, moved: 1, skipped: 0, renamed: 0,
              createdDirectories: result.createdDirectories, operations: [item], startedAt: result.startedAt, finishedAt: result.finishedAt)
    }
}
