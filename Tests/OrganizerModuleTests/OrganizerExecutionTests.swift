import Foundation
import XCTest
@testable import OrganizerModule

final class OrganizerExecutionTests: OrganizerTestCase {
    func testRollbackFailureShowsOnlyFiveLocationsAndTheTotal() {
        let items = (0..<6).map { index in
            OrganizerUnrestoredItem(
                source: root.appendingPathComponent("original-\(index).pdf"),
                currentURL: root.appendingPathComponent("destino-\(index).pdf")
            )
        }
        let failure = OrganizerRollbackFailure(originalError: CancellationError(), unrestored: items)
        XCTAssertTrue(failure.localizedDescription.contains("6 archivos"))
        XCTAssertTrue(failure.localizedDescription.contains("destino-4.pdf"))
        XCTAssertFalse(failure.localizedDescription.contains("destino-5.pdf"))
        XCTAssertTrue(failure.localizedDescription.contains("5 de 6"))
    }

    func testFingerprintFailureAfterMoveRestoresEvenUnrecordedFingerprint() throws {
        let source = try write("a.pdf", contents: "original")
        let plan = try OrganizerPlanner().buildPlan(folder: root)
        let manager = FailingMoveFileManager()
        manager.failDestinationFingerprint = true
        XCTAssertThrowsError(try makeExecutor(fileManager: manager).execute(plan: plan)) { error in
            XCTAssertFalse(error is OrganizerRollbackFailure)
        }
        XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), "original")
        XCTAssertFalse(FileManager.default.fileExists(atPath: plan.operations[0].destination.path))
    }

    func testRollbackReportsOriginalErrorAndUnrestoredLocations() throws {
        try write("a.pdf", contents: "original")
        let plan = try OrganizerPlanner().buildPlan(folder: root)
        let manager = FailingMoveFileManager()
        manager.failDestinationFingerprint = true
        manager.failRestoration = true
        XCTAssertThrowsError(try makeExecutor(fileManager: manager).execute(plan: plan)) { error in
            guard let failure = error as? OrganizerRollbackFailure else { return XCTFail("Falta el diagnóstico de restauración") }
            XCTAssertEqual((failure.originalError as NSError).code, 123)
            XCTAssertEqual(failure.unrestored.map(\.currentURL), [plan.operations[0].destination])
            XCTAssertTrue(failure.localizedDescription.contains(plan.operations[0].destination.path))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: plan.operations[0].source.path))
        XCTAssertEqual(try String(contentsOf: plan.operations[0].destination, encoding: .utf8), "original")
    }

    func testRollbackDoesNotOverwriteReoccupiedSource() throws {
        let source = try write("a.pdf", contents: "original")
        let plan = try OrganizerPlanner().buildPlan(folder: root)
        let manager = FailingMoveFileManager()
        manager.failDestinationFingerprint = true
        manager.reoccupySource = true
        XCTAssertThrowsError(try makeExecutor(fileManager: manager).execute(plan: plan)) { error in
            XCTAssertEqual((error as? OrganizerRollbackFailure)?.unrestored.count, 1)
        }
        XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), "ajeno")
        XCTAssertEqual(try String(contentsOf: plan.operations[0].destination, encoding: .utf8), "original")
    }

    func testCancellationWithRollbackFailureKeepsCancellationCause() async throws {
        try write("a.pdf")
        try write("b.pdf")
        let plan = try OrganizerPlanner().buildPlan(folder: root)
        let manager = FailingMoveFileManager()
        manager.failRestoration = true
        let executor = try makeExecutor(fileManager: manager)
        let task = Task.detached {
            try executor.execute(plan: plan) { update in
                if update.completed == 1 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        do { _ = try await task.value; XCTFail("Debe cancelar") }
        catch let failure as OrganizerRollbackFailure {
            XCTAssertTrue(failure.originalError is CancellationError)
            XCTAssertEqual(failure.unrestored.count, 1)
        }
    }

    func testCustomDestinationSymlinkCannotMoveOutsideChosenFolder() throws {
        let source = try write("modelo.xyz", contents: "original")
        let outside = root.deletingLastPathComponent().appendingPathComponent("outside-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outside) }
        let options = OrganizerOptions(customRules: ["xyz": .init(category: "Modelos", formatFolder: "XYZ")])
        let plan = try OrganizerPlanner().buildPlan(folder: root, options: options)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Modelos"), withDestinationURL: outside)
        XCTAssertThrowsError(try makeExecutor().execute(plan: plan))
        XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), "original")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: outside.path), [])
    }

    func testExecuteSelectedFilesAndUndo() throws {
        let first = try write("a.pdf", contents: "a")
        let second = try write("b.pdf", contents: "b")
        let plan = try OrganizerPlanner().buildPlan(folder: root)
        let selected = Set(plan.operations.filter { $0.source.lastPathComponent == "a.pdf" }.map(\.id))
        let result = try makeExecutor().execute(plan: plan, selectedIDs: selected)
        XCTAssertEqual(result.moved, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.path))

        let history = try makeHistory()
        try history.save(result)
        let undo = try history.undo(recordID: result.operationID)
        XCTAssertEqual(undo.status, .undone)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
    }

    func testSourceChangeInvalidatesEntirePlan() throws {
        let first = try write("a.pdf", contents: "a")
        let second = try write("b.pdf", contents: "b")
        let plan = try OrganizerPlanner().buildPlan(folder: root)
        try Data("changed-size".utf8).write(to: second)
        XCTAssertThrowsError(try makeExecutor().execute(plan: plan))
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Documentos").path))
    }

    func testDestinationAppearingAfterPreviewPreventsOverwrite() throws {
        try write("foto.png", contents: "new")
        let plan = try OrganizerPlanner().buildPlan(folder: root)
        let destination = try XCTUnwrap(plan.operations.first?.destination)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("foreign".utf8).write(to: destination)
        XCTAssertThrowsError(try makeExecutor().execute(plan: plan))
        XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "foreign")
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("foto.png").path))
    }

    func testUndoSkipsModifiedDestination() throws {
        let original = try write("manual.pdf", contents: "x")
        let result = try makeExecutor().execute(plan: OrganizerPlanner().buildPlan(folder: root))
        let history = try makeHistory()
        try history.save(result)
        let destination = try XCTUnwrap(result.operations.first?.destination)
        try Data("modified-content".utf8).write(to: destination)
        let undo = try history.undo(recordID: result.operationID)
        XCTAssertEqual(undo.status, .undoUnavailable)
        XCTAssertEqual(undo.skipped, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: original.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.path))
    }

    func testUndoKeepsFoldersWithForeignContent() throws {
        let original = try write("manual.pdf")
        let result = try makeExecutor().execute(plan: OrganizerPlanner().buildPlan(folder: root))
        let targetFolder = root.appendingPathComponent("Documentos/PDF")
        try Data("keep".utf8).write(to: targetFolder.appendingPathComponent("ajeno.txt"))
        let history = try makeHistory()
        try history.save(result)
        let undo = try history.undo(recordID: result.operationID)
        XCTAssertEqual(undo.restored, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: targetFolder.appendingPathComponent("ajeno.txt").path))
    }

    func testCancelledExecutionDoesNotMoveAnything() async throws {
        try write("a.pdf")
        let plan = try OrganizerPlanner().buildPlan(folder: root)
        let executor = try makeExecutor()
        let task = Task.detached { () throws -> OrganizerExecutionResult in
            withUnsafeCurrentTask { $0?.cancel() }
            return try executor.execute(plan: plan)
        }
        do {
            _ = try await task.value
            XCTFail("La operación cancelada no debería completarse")
        } catch is CancellationError {
            // Resultado esperado.
        } catch {
            XCTFail("Error inesperado: \(error)")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("a.pdf").path))
    }

    func testCancellationAfterFirstMoveRollsBackCompletedMoves() async throws {
        try write("a.pdf")
        try write("b.pdf")
        let plan = try OrganizerPlanner().buildPlan(folder: root)
        let executor = try makeExecutor()
        let task = Task.detached { () throws -> OrganizerExecutionResult in
            try executor.execute(plan: plan) { update in
                if update.completed == 1 {
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            }
        }
        do {
            _ = try await task.value
            XCTFail("La operación cancelada no debería completarse")
        } catch is CancellationError {
            // Resultado esperado.
        } catch {
            XCTFail("Error inesperado: \(error)")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("a.pdf").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("b.pdf").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Documentos").path))
    }

    func testCSVIncludesIncludedAndExcludedRows() throws {
        try write("a.pdf")
        try write("b.pdf")
        let plan = try OrganizerPlanner().buildPlan(folder: root)
        let selected = Set([try XCTUnwrap(plan.operations.first?.id)])
        let output = root.appendingPathComponent("plan.csv")
        try OrganizerCSVExporter().export(plan: plan, to: output, selectedIDs: selected)
        let text = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(text.contains("Incluido"))
        XCTAssertTrue(text.contains("Excluido"))
    }
}

private final class FailingMoveFileManager: FileManager, @unchecked Sendable {
    var failDestinationFingerprint = false
    var failRestoration = false
    var reoccupySource = false
    private var destinations = Set<String>()

    override func moveItem(at srcURL: URL, to dstURL: URL) throws {
        if destinations.contains(srcURL.path) && failRestoration {
            throw NSError(domain: "Test.Restore", code: 456)
        }
        try super.moveItem(at: srcURL, to: dstURL)
        destinations.insert(dstURL.path)
        if reoccupySource { try Data("ajeno".utf8).write(to: srcURL) }
    }

    override func attributesOfItem(atPath path: String) throws -> [FileAttributeKey: Any] {
        if failDestinationFingerprint && destinations.contains(path) {
            throw NSError(domain: "Test.Fingerprint", code: 123)
        }
        return try super.attributesOfItem(atPath: path)
    }
}
