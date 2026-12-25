import XCTest
@testable import ZEUVECore

final class OperationOutcomeTests: XCTestCase {
    func testCommonRuleCoversEveryApprovedSituation() {
        let cases: [(OperationOutcome, OperationStatus, String)] = [
            (.init(succeeded: 3), .completed, "Completada"),
            (.init(succeeded: 0, skipped: 3), .completed, "Completada"),
            (.init(succeeded: 1, failed: 2), .completed, "Completada con errores: 1 correcta, 2 fallidas"),
            (.init(succeeded: 2, failed: 1), .completed, "Completada con errores: 2 correctas, 1 fallida"),
            (.init(succeeded: 0, skipped: 1, failed: 2), .failed, "Fallida"),
            (.init(succeeded: 1, unprocessed: 4), .cancelled, "Cancelada: 1 completado, 4 sin procesar"),
        ]
        for (outcome, status, text) in cases {
            XCTAssertEqual(outcome.status, status, text)
            XCTAssertEqual(outcome.statusText(), text)
        }
        XCTAssertEqual(OperationOutcome(succeeded: 37, unprocessed: 63).statusText(succeededWord: ("retirado", "retirados")),
                       "Cancelada: 37 retirados, 63 sin procesar")
    }

    func testSelectedAlwaysEqualsTheSumOfItsParts() {
        let outcome = OperationOutcome(selected: 100, succeeded: 37, skipped: 2, failed: 1)
        XCTAssertEqual(outcome.unprocessed, 60)
        XCTAssertEqual(outcome.selected, 100)
        XCTAssertEqual(OperationOutcome(selected: 1, succeeded: 2, skipped: 0, failed: 0).unprocessed, 0)
    }

    func testOldRecordsAreCorrectedOnlyWhenShown() {
        let record = OperationHistoryRecord(moduleID: "m", kind: "k", baseFolder: nil, status: .completed, undoAvailable: false,
                                            payload: Data(), summary: .init(title: "", subtitle: "", outcome: .init(succeeded: 0, failed: 2)))
        XCTAssertEqual(record.status, .completed)
        XCTAssertEqual(record.displayStatus, .failed)
        XCTAssertEqual(record.statusText, "Fallida")
        var undone = record; undone.status = .undone
        XCTAssertEqual(undone.statusText, "Deshecha")
    }
}

final class PublicationTemporaryRegistryTests: XCTestCase {
    private var root: URL!
    private var records: URL { root.appendingPathComponent("registro") }
    private var output: URL { root.appendingPathComponent("salida") }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    private func recordCount() throws -> Int { try FileManager.default.contentsOfDirectory(atPath: records.path).count }

    /// Reproduce un cierre brusco: la anotación existe pero nadie la mantiene bloqueada.
    private func abandon(_ temporary: URL, restore: URL? = nil) throws {
        try FileManager.default.createDirectory(at: records, withIntermediateDirectories: true)
        var object = ["temporaryPath": temporary.path]
        object["restorePath"] = restore?.path
        try JSONSerialization.data(withJSONObject: object).write(to: records.appendingPathComponent(UUID().uuidString + ".json"))
    }

    func testReservationExistsBeforeTheTemporaryAndDisappearsAfterwards() throws {
        let registry = PublicationTemporaryRegistry(directory: records)
        let ticket = registry.reserve(in: output)
        XCTAssertEqual(try recordCount(), 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: ticket.url.path))
        try Data("x".utf8).write(to: ticket.url)
        // Una publicación viva, también desde otra instancia, no se toca.
        XCTAssertEqual(PublicationTemporaryRegistry(directory: records).cleanAbandoned(), 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: ticket.url.path))
        try FileManager.default.removeItem(at: ticket.url)
        ticket.close()
        XCTAssertEqual(try recordCount(), 0)
    }

    func testOnlyRecordedLeftoversAreCleaned() throws {
        let recorded = output.appendingPathComponent(".zeuve-publish-\(UUID().uuidString)")
        let similar = output.appendingPathComponent(".zeuve-publish-\(UUID().uuidString)")
        let foreign = output.appendingPathComponent("vacaciones.mp4")
        for url in [recorded, similar, foreign] { try Data("x".utf8).write(to: url) }
        try abandon(recorded)
        try abandon(foreign) // Una anotación manipulada nunca alcanza un archivo del usuario.
        XCTAssertEqual(PublicationTemporaryRegistry(directory: records).cleanAbandoned(), 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: recorded.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: similar.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: foreign.path))
        XCTAssertEqual(try recordCount(), 0)
    }

    func testInterruptedReplacementReturnsThePreviousVersion() throws {
        let backup = output.appendingPathComponent(".zeuve-backup-\(UUID().uuidString)")
        let destination = output.appendingPathComponent("resultado")
        try Data("anterior".utf8).write(to: backup)
        try abandon(backup, restore: destination)
        XCTAssertEqual(PublicationTemporaryRegistry(directory: records).cleanAbandoned(), 1)
        XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "anterior")
        XCTAssertFalse(FileManager.default.fileExists(atPath: backup.path))
    }

    func testMissingVolumeKeepsTheRecordForLater() throws {
        try abandon(root.appendingPathComponent("disco-ausente/.zeuve-publish-\(UUID().uuidString)"))
        XCTAssertEqual(PublicationTemporaryRegistry(directory: records).cleanAbandoned(), 0)
        XCTAssertEqual(try recordCount(), 1)
    }
}
