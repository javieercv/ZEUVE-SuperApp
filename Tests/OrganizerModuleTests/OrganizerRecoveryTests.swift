import Foundation
import XCTest
import Darwin
import ZEUVECore
import ZEUVEStorage
import ZEUVEOperations
@testable import OrganizerModule

final class OrganizerRecoveryTests: OrganizerTestCase {
    private func storage() throws -> (SQLiteDatabase, HistoryRepository, OrganizerJournalRepository) {
        let db = try SQLiteDatabase(url: root.appendingPathComponent("data/history.sqlite"))
        let history = try HistoryRepository(database: db)
        return (db, history, try history.journalRepository())
    }

    private func fixture(_ count: Int) throws -> OrganizerPlan {
        for index in 0..<count { try write("files/file-\(index).pdf", contents: "synthetic-content-\(index)") }
        return try OrganizerPlanner().buildPlan(folder: root.appendingPathComponent("files"))
    }

    private func snapshot(_ plan: OrganizerPlan) throws -> [URL: (UInt64, Data)] {
        try Dictionary(uniqueKeysWithValues: plan.operations.map {
            ($0.source, (try XCTUnwrap((FileManager.default.attributesOfItem(atPath: $0.source.path)[.systemFileNumber] as? NSNumber)?.uint64Value),
                         try Data(contentsOf: $0.source)))
        })
    }

    private func assertOriginals(_ snapshot: [URL: (UInt64, Data)], file: StaticString = #filePath, line: UInt = #line) throws {
        for (url, expected) in snapshot {
            XCTAssertEqual(try Data(contentsOf: url), expected.1, file: file, line: line)
            XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? NSNumber)?.uint64Value,
                           expected.0, file: file, line: line)
        }
    }

    func testProductionEntryPointKeepsLeaseThroughHistoryAndReturnsRecoverableReceiptOnFailure() throws {
        let plan = try fixture(3)
        let (db, repo, journal) = try storage()
        let service = OrganizerHistoryService(repository: repo)
        let id = UUID()
        let receipt = try service.execute(plan: plan, operationID: id, checkpoint: { checkpoint in
            if case .beforeHistory = checkpoint {
                do {
                    _ = try journal.acquire(id: id)
                    XCTFail("El bloqueo debe seguir activo hasta guardar el historial")
                } catch { XCTAssertEqual(error as? OrganizerJournalError, .busy) }
            }
        })
        XCTAssertTrue(receipt.historySaved)
        XCTAssertNotNil(try repo.record(id: id))
        XCTAssertNil(try journal.record(id: id))
        XCTAssertNoThrow(try journal.acquire(id: id))
        // A failure deleting the journal must also roll back the history insert.
        try db.execute("CREATE TRIGGER fail_finish BEFORE DELETE ON organizer_journal BEGIN SELECT RAISE(FAIL, 'fixture'); END")
        let nextFolder = root.appendingPathComponent("other")
        try FileManager.default.createDirectory(at: nextFolder, withIntermediateDirectories: true)
        try Data("fixture".utf8).write(to: nextFolder.appendingPathComponent("a.pdf"))
        let next = try service.execute(plan: OrganizerPlanner().buildPlan(folder: nextFolder))
        XCTAssertFalse(next.historySaved)
        XCTAssertNotNil(next.historyError)
        XCTAssertNotNil(try journal.record(id: next.execution.operationID))
        XCTAssertNil(try repo.record(id: next.execution.operationID))
    }

    func testLockFilesAreRemovedAndCanBeReacquired() throws {
        let (db, _, journal) = try storage()
        let id = UUID()
        for _ in 0..<50 {
            let lease = try journal.acquire(id: id)
            withExtendedLifetime(lease) {}
        }
        let folder = db.url.resolvingSymlinksInPath().appendingPathExtension("organizer-locks")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }

    // Requiere un volumen de prueba exFAT ya montado; nunca crea ni formatea discos.
    func testVolumeWithoutExclusiveRenameOrganizesRecoversAndLeavesNoExtraFiles() async throws {
        guard let path = ProcessInfo.processInfo.environment["ZEUVE_EXFAT_ROOT"] else {
            throw XCTSkip("Indicar un volumen exFAT de prueba en ZEUVE_EXFAT_ROOT.")
        }
        let folder = URL(fileURLWithPath: path).appendingPathComponent("zeuve-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        for index in 0..<20 { try Data("fixture-\(index)".utf8).write(to: folder.appendingPathComponent("\(index).pdf")) }
        let before = try FileManager.default.subpathsOfDirectory(atPath: folder.path).sorted()
        let (_, repo, journal) = try storage()
        let service = OrganizerHistoryService(repository: repo)
        let receipt = try service.execute(plan: OrganizerPlanner().buildPlan(folder: folder))
        XCTAssertEqual(receipt.execution.moved, 20)
        XCTAssertEqual(try service.undo(recordID: receipt.execution.operationID).restored, 20)
        XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: folder.path).sorted(), before)
        // El destino ocupado tampoco se sustituye sin movimiento exclusivo.
        let again = try OrganizerExecutor(journal: journal).execute(plan: OrganizerPlanner().buildPlan(folder: folder))
        try Data("ajeno".utf8).write(to: again.operations[0].source)
        let result = try await OrganizerRecoveryService(journal: journal, coordinator: .init()).restore(operationID: again.operationID)
        XCTAssertEqual(result.restored, 19)
        XCTAssertEqual(try String(contentsOf: again.operations[0].source, encoding: .utf8), "ajeno")
    }

    func testIdentityRoundTrip() throws {
        let plan = try fixture(1)
        let (_, _, journal) = try storage()
        let result = try OrganizerExecutor(journal: journal).execute(plan: plan)
        let item = result.operations[0]
        let engine = OrganizerRestorationEngine(fileManager: .default)
        XCTAssertTrue(engine.matches(item, attributes: try FileManager.default.attributesOfItem(atPath: item.destination.path)))
        XCTAssertNoThrow(try engine.validatePath(item.source, baseFolder: result.baseFolder))
        XCTAssertNoThrow(try engine.validatePath(item.destination, baseFolder: result.baseFolder))
        XCTAssertEqual(engine.inspect(item, baseFolder: result.baseFolder), .restorable)
        var info = stat()
        lstat(item.destination.path, &info)
        let value = Int64(((Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9) * 1e9).rounded())
        // El criterio original era la igualdad exacta. Esta fórmula suma desde 1970 y `Date` desde 2001: a veces
        // redondean al `Double` contiguo, separado 256 ns. La app siempre usa la segunda y compara con exactitud.
        XCTAssertLessThanOrEqual(abs(value - item.destinationFingerprint.modificationTimeNanoseconds), 256)
        XCTAssertEqual(try FileFingerprint.read(from: item.destination), item.destinationFingerprint)
    }

    func testRealSIGKILLAtEveryExecutionBoundary() async throws {
        for checkpoint in ["beforePlan", "planSaved", "move2", "beforeHistory"] {
            let folder = root.appendingPathComponent(checkpoint)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for i in 0..<4 { try Data("fixture-\(i)".utf8).write(to: folder.appendingPathComponent("\(i).pdf")) }
            let plan = try OrganizerPlanner().buildPlan(folder: folder)
            let originals = try snapshot(plan)
            let (_, _, journal) = try storage()
            let id = UUID()
            let child = try CrashChild(mode: "organize", database: root.appendingPathComponent("data/history.sqlite"), folder: folder,
                                       id: id, checkpoint: checkpoint)
            defer { child.stop() }
            XCTAssertEqual(try child.line(), "READY \(checkpoint)")
            // Live execution cannot be listed or recovered while its flock is held.
            let service = OrganizerRecoveryService(journal: journal, coordinator: OperationCoordinator())
            XCTAssertTrue(try service.abandonedOperations().isEmpty)
            child.killAndWait()
            XCTAssertEqual(child.process.terminationReason, .uncaughtSignal)
            XCTAssertEqual(child.process.terminationStatus, SIGKILL)
            let records = try service.abandonedOperations()
            XCTAssertEqual(records.count, checkpoint == "beforePlan" ? 0 : 1)
            let result = try await service.restore(operationID: id)
            XCTAssertTrue(result.closed)
            try assertOriginals(originals)
            let second = try await service.restore(operationID: id)
            XCTAssertEqual(second.restored, 0)
            XCTAssertTrue(try journal.ids().isEmpty)
            try FileManager.default.removeItem(at: folder)
        }
    }

    func testRealSIGKILLDuringUndoCountsAlreadyRestoredAsRestored() throws {
        let plan = try fixture(6)
        let originals = try snapshot(plan)
        let (_, repository, journal) = try storage()
        let execution = try OrganizerExecutor(journal: journal).execute(plan: plan)
        let history = OrganizerHistoryService(repository: repository)
        try history.save(execution)
        let child = try CrashChild(mode: "undo", database: root.appendingPathComponent("data/history.sqlite"), folder: plan.baseFolder,
                                   id: execution.operationID, checkpoint: "restore3")
        defer { child.stop() }
        XCTAssertEqual(try child.line(), "READY restore3")
        child.killAndWait()
        let retried = try history.undo(recordID: execution.operationID)
        XCTAssertEqual(retried.restored, 6)
        XCTAssertEqual(retried.skipped, 0)
        XCTAssertEqual(retried.movedThisAttempt, 3)
        XCTAssertEqual(retried.items.filter { $0.outcome == .alreadyInSource }.count, 3)
        try assertOriginals(originals)
        XCTAssertFalse(try XCTUnwrap(repository.record(id: execution.operationID)).undoAvailable)
    }

    func testRealSIGKILLDuringRecoveryAndTwoProcessesCannotRecoverTogether() async throws {
        let plan = try fixture(6)
        let originals = try snapshot(plan)
        let (_, _, journal) = try storage()
        let execution = try OrganizerExecutor(journal: journal).execute(plan: plan)
        let child = try CrashChild(mode: "recover", database: root.appendingPathComponent("data/history.sqlite"), folder: plan.baseFolder,
                                   id: execution.operationID, checkpoint: "restore3")
        defer { child.stop() }
        XCTAssertEqual(try child.line(), "READY restore3")
        let competitor = try CrashChild(mode: "recover", database: root.appendingPathComponent("data/history.sqlite"), folder: plan.baseFolder,
                                        id: execution.operationID, checkpoint: "none")
        defer { competitor.stop() }
        XCTAssertEqual(try competitor.line(), "BUSY")
        competitor.process.waitUntilExit()
        XCTAssertEqual(competitor.process.terminationStatus, 2)
        child.killAndWait()
        let service = OrganizerRecoveryService(journal: journal, coordinator: OperationCoordinator())
        let retried = try await service.restore(operationID: execution.operationID)
        XCTAssertEqual(retried.restored, 3)
        XCTAssertEqual(retried.alreadyInSource, 3)
        XCTAssertTrue(retried.closed)
        try assertOriginals(originals)
        let second = try await service.restore(operationID: execution.operationID)
        XCTAssertEqual(second.restored, 0)
    }

    func testJournalWriteFailureMovesNothingAndRestoresPragmas() throws {
        let plan = try fixture(3)
        let originals = try snapshot(plan)
        let (database, _, journal) = try storage()
        try database.execute("PRAGMA synchronous = NORMAL")
        try database.execute("PRAGMA fullfsync = OFF")
        try database.execute("CREATE TRIGGER fail_plan BEFORE INSERT ON organizer_journal BEGIN SELECT RAISE(FAIL, 'fixture'); END")
        XCTAssertThrowsError(try OrganizerExecutor(journal: journal).execute(plan: plan)) {
            XCTAssertEqual($0 as? OrganizerJournalError, .planNotSaved)
            XCTAssertTrue($0.localizedDescription.contains("No se ha movido ningún archivo"))
        }
        try assertOriginals(originals)
        XCTAssertTrue(try journal.ids().isEmpty)
        XCTAssertEqual(try database.query("PRAGMA synchronous")[0].integer("synchronous"), 1)
        XCTAssertEqual(try database.query("PRAGMA fullfsync")[0].integer("fullfsync"), 0)
    }

    func testHistoryFailureLeavesJournalAndAtomicKeepAsIsCanBeUndone() async throws {
        let plan = try fixture(4)
        let originals = try snapshot(plan)
        let (db, repository, journal) = try storage()
        let result = try OrganizerExecutor(journal: journal).execute(plan: plan)
        try db.execute("CREATE TRIGGER fail_history BEFORE INSERT ON operation_history BEGIN SELECT RAISE(FAIL, 'fixture'); END")
        let history = OrganizerHistoryService(repository: repository)
        XCTAssertThrowsError(try history.save(result))
        XCTAssertNotNil(try journal.record(id: result.operationID))
        XCTAssertNil(try repository.record(id: result.operationID))
        let recovery = OrganizerRecoveryService(journal: journal, coordinator: OperationCoordinator())
        do { _ = try await recovery.keepAsIs(operationID: result.operationID); XCTFail("Debe fallar") } catch {}
        XCTAssertNotNil(try journal.record(id: result.operationID))
        try db.execute("DROP TRIGGER fail_history")
        let record = try await recovery.keepAsIs(operationID: result.operationID)
        XCTAssertEqual(record.id, result.operationID)
        XCTAssertTrue(record.undoAvailable)
        XCTAssertNil(try journal.record(id: result.operationID))
        XCTAssertEqual(try history.undo(recordID: record.id).restored, 4)
        try assertOriginals(originals)
    }

    func testThousandFilesFiftyConflictsRetryRestoresExactlyFifty() throws {
        let plan = try fixture(1_000)
        let originals = try snapshot(plan)
        let (_, repository, journal) = try storage()
        let result = try OrganizerExecutor(journal: journal).execute(plan: plan)
        let history = OrganizerHistoryService(repository: repository)
        try history.save(result)
        let occupied = Array(result.operations.prefix(50))
        for item in occupied { try Data("foreign".utf8).write(to: item.source) }
        let first = try history.undo(recordID: result.operationID)
        XCTAssertEqual(first.restored, 950)
        XCTAssertEqual(first.movedThisAttempt, 950)
        XCTAssertEqual(first.skipped, 50)
        XCTAssertTrue(try XCTUnwrap(repository.record(id: result.operationID)).undoAvailable)
        for item in occupied {
            XCTAssertEqual(try String(contentsOf: item.source, encoding: .utf8), "foreign")
            try FileManager.default.removeItem(at: item.source) // only our fixture conflicts
        }
        let second = try history.undo(recordID: result.operationID)
        XCTAssertEqual(second.restored, 50)
        XCTAssertEqual(second.movedThisAttempt, 50)
        XCTAssertEqual(second.skipped, 0)
        XCTAssertEqual(second.status, .undone)
        try assertOriginals(originals)
    }

    func testAllSourcesOccupiedNeverOverwritesAndThirtyIssuesSurviveReopen() throws {
        let plan = try fixture(30)
        let (_, repository, journal) = try storage()
        let result = try OrganizerExecutor(journal: journal).execute(plan: plan)
        let history = OrganizerHistoryService(repository: repository)
        try history.save(result)
        for item in result.operations { try Data("foreign".utf8).write(to: item.source) }
        let undo = try history.undo(recordID: result.operationID)
        XCTAssertEqual(undo.restored, 0)
        XCTAssertEqual(undo.items.filter { $0.outcome == .retryableConflict }.count, 30)
        let reopened = try HistoryRepository(database: SQLiteDatabase(url: root.appendingPathComponent("data/history.sqlite")))
        let details = try OrganizerHistoryService(repository: reopened).detail(recordID: result.operationID)
        XCTAssertEqual(details.undoItems?.count, 30)
        XCTAssertEqual(details.undoDetails.count, 30)
        let entries = try OrganizerHistoryService(repository: reopened).entries()
        XCTAssertEqual(entries[0].summary.counts["undoIssues"], 30)
        XCTAssertTrue(entries[0].record.payload.isEmpty)
        for item in result.operations {
            XCTAssertEqual(try String(contentsOf: item.source, encoding: .utf8), "foreign")
            XCTAssertTrue(FileManager.default.fileExists(atPath: item.destination.path))
        }
    }

    func testModifiedMissingRenamedAndReplacedIdentityAreNeverMoved() throws {
        let plan = try fixture(4)
        let (_, repository, journal) = try storage()
        let result = try OrganizerExecutor(journal: journal).execute(plan: plan)
        let history = OrganizerHistoryService(repository: repository)
        try history.save(result)
        let items = result.operations
        try Data("modified".utf8).write(to: items[0].destination)
        try FileManager.default.removeItem(at: items[1].destination)
        let renamed = items[2].destination.appendingPathExtension("renamed")
        try FileManager.default.moveItem(at: items[2].destination, to: renamed)
        let originalDate = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: items[3].destination.path)[.modificationDate] as? Date)
        let data = try Data(contentsOf: items[3].destination)
        try FileManager.default.removeItem(at: items[3].destination)
        try data.write(to: items[3].destination)
        try FileManager.default.setAttributes([.modificationDate: originalDate], ofItemAtPath: items[3].destination.path)
        let undo = try history.undo(recordID: result.operationID)
        XCTAssertEqual(undo.restored, 0)
        XCTAssertEqual(undo.items.filter { $0.outcome == .missing }.count, 2)
        XCTAssertEqual(undo.items.filter { $0.outcome == .modified }.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamed.path))
    }

    func testUndoPersistenceErrorIsDistinctAndRetryRecognizesRestoredFiles() throws {
        let plan = try fixture(3)
        let originals = try snapshot(plan)
        let (db, repository, journal) = try storage()
        let execution = try OrganizerExecutor(journal: journal).execute(plan: plan)
        let history = OrganizerHistoryService(repository: repository)
        try history.save(execution)
        try db.execute("CREATE TRIGGER fail_undo BEFORE UPDATE ON operation_history BEGIN SELECT RAISE(FAIL, 'fixture'); END")
        XCTAssertThrowsError(try history.undo(recordID: execution.operationID)) {
            XCTAssertEqual(($0 as? OrganizerUndoPersistenceFailure)?.result.restored, 3)
        }
        try assertOriginals(originals)
        try db.execute("DROP TRIGGER fail_undo")
        let retry = try history.undo(recordID: execution.operationID)
        XCTAssertEqual(retry.restored, 3)
        XCTAssertEqual(retry.movedThisAttempt, 0)
        XCTAssertEqual(retry.skipped, 0)
    }

    func testLegacyBlockedRecordCanBeRevalidatedOnlyByIDAndWrongModuleIsRejected() throws {
        let plan = try fixture(2)
        let (_, repository, journal) = try storage()
        let execution = try OrganizerExecutor(journal: journal).execute(plan: plan)
        let history = OrganizerHistoryService(repository: repository)
        let current = try history.save(execution)
        // Exact old JSON shape: no identity or structured outcomes.
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: current.payload) as? [String: Any])
        var oldExecution = try XCTUnwrap(object["execution"] as? [String: Any])
        oldExecution["operations"] = (try XCTUnwrap(oldExecution["operations"] as? [[String: Any]])).map {
            var item = $0; item.removeValue(forKey: "identity"); return item
        }
        object["execution"] = oldExecution
        object.removeValue(forKey: "undoItems")
        let oldData = try JSONSerialization.data(withJSONObject: object)
        try repository.updateUndoState(id: current.id, status: .undoUnavailable, undoAvailable: false, payload: oldData)
        XCTAssertFalse(try history.entries()[0].record.undoAvailable)
        XCTAssertTrue(try history.hasRecoverableItems(recordID: current.id))
        XCTAssertFalse(try XCTUnwrap(repository.record(id: current.id)).undoAvailable)
        XCTAssertTrue(try history.revalidateUndo(recordID: current.id))
        XCTAssertEqual(try history.undo(recordID: current.id).restored, 2)
        let foreign = OperationHistoryRecord(moduleID: "com.zeuve.other", kind: "organize", baseFolder: nil,
            status: .completed, undoAvailable: true, payload: oldData)
        try repository.add(foreign)
        XCTAssertThrowsError(try history.undo(recordID: foreign.id)) { XCTAssertEqual($0 as? OrganizerError, .noHistoryRecord) }
        XCTAssertThrowsError(try history.detail(recordID: foreign.id))
    }
    func testListingTwentyTenThousandFileHistoriesUsesBoundedMemoryInFreshProcesses() throws {
        let (db, repository, _) = try storage()
        let base = root.appendingPathComponent(String(repeating: "fixture", count: 15))
        let operations = (0..<10_000).map { index in
            OrganizerExecutionItem(source: base.appendingPathComponent("source-\(index).pdf"),
                destination: base.appendingPathComponent("Documentos/PDF/source-\(index).pdf"),
                destinationFingerprint: FileFingerprint(size: 42, modificationTimeNanoseconds: 123))
        }
        let execution = OrganizerExecutionResult(operationID: UUID(), baseFolder: base, moved: 10_000,
            skipped: 0, renamed: 0, createdDirectories: [], operations: operations, startedAt: Date(), finishedAt: Date())
        let payload = try JSONEncoder().encode(OrganizerHistoryPayload(execution: execution))
        for _ in 0..<20 {
            try repository.add(.init(moduleID: organizerModuleIdentifier, kind: "organize", baseFolder: base.path,
                status: .completed, undoAvailable: true, payload: payload))
        }
        for mode in ["listOrganizer", "listGlobal"] {
            try db.execute("UPDATE operation_history SET summary = NULL")
            let child = try CrashChild(mode: mode, database: root.appendingPathComponent("data/history.sqlite"), folder: base,
                                       id: UUID(), checkpoint: "none")
            defer { child.stop() }
            let report = try child.line().split(separator: " ")
            XCTAssertEqual(report.first, "MEMORY")
            XCTAssertEqual(report.count, 5)
            guard report.count == 5 else { continue }
            let bytes = try XCTUnwrap(Int(report[1]))
            print("HISTORY_MEMORY mode=\(mode) addedPeakBytes=\(bytes) seconds=\(report[2]) payloadBytesPerRecord=\(payload.count)")
            XCTAssertLessThan(bytes, 100 * 1_024 * 1_024)
            XCTAssertEqual(report[3], "20")
            XCTAssertEqual(report[4], "0")
            child.process.waitUntilExit()
            XCTAssertEqual(child.process.terminationStatus, 0)
        }
        let records = try OrganizerHistoryService(repository: repository).entries()
        XCTAssertEqual(records.count, 20)
        XCTAssertTrue(records.allSatisfy { $0.record.payload.isEmpty && $0.summary.counts["moved"] == 10_000 })
    }

}

/// Separate process and pipe handshake, with a bounded wait only for a missing
/// protocol message. No sleep/polling is used to decide when to kill the child.
private final class CrashChild: @unchecked Sendable {
    let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let condition = NSCondition()
    private var bytes = Data()
    private var ended = false

    init(mode: String, database: URL, folder: URL, id: UUID, checkpoint: String) throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let candidates = [root.appendingPathComponent(".build/debug/OrganizerCrashHelper"),
                          root.appendingPathComponent(".build/out/Products/Debug/OrganizerCrashHelper")]
        process.executableURL = try XCTUnwrap(candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) })
        process.arguments = [mode, database.path, folder.path, id.uuidString, checkpoint]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.standardError
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            guard let self else { return }
            let data = handle.availableData
            condition.lock()
            bytes.append(data)
            if data.isEmpty { ended = true }
            condition.broadcast()
            condition.unlock()
        }
        try process.run()
    }

    func line() throws -> String {
        condition.lock()
        defer { condition.unlock() }
        let deadline = Date().addingTimeInterval(10)
        while !bytes.contains(10) && !ended {
            guard condition.wait(until: deadline) else { throw NSError(domain: "Fixture.PipeTimeout", code: 1) }
        }
        guard let newline = bytes.firstIndex(of: 10) else { throw NSError(domain: "Fixture.PipeEOF", code: 1) }
        let line = String(decoding: bytes[..<newline], as: UTF8.self)
        bytes.removeSubrange(...newline)
        return line
    }

    func killAndWait() {
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        process.waitUntilExit()
    }
    func stop() {
        killAndWait()
        output.fileHandleForReading.readabilityHandler = nil
        try? input.fileHandleForWriting.close()
        try? output.fileHandleForReading.close()
    }
}
