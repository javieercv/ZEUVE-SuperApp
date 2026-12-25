import XCTest
@testable import OrganizerModule
import ZEUVECore
import ZEUVEStorage

final class OrganizerInterruptedHistoryTests: OrganizerTestCase {
    func testFailedAndCancelledOrganizationsAreRecordedWithoutUndo() throws {
        let history = try makeHistory()
        for (reason, text) in [("Disco lleno", "Fallida"), (nil, "Cancelada: 0 completados, 7 sin procesar")] as [(String?, String)] {
            let id = UUID()
            try history.saveInterrupted(id: id, baseFolder: root, selected: 7, startedAt: Date(), reason: reason)
            try history.saveInterrupted(id: id, baseFolder: root, selected: 7, startedAt: Date(), reason: "repetido")
            let entry = try XCTUnwrap(history.entries().first { $0.id == id })
            XCTAssertEqual(entry.record.statusText, text)
            XCTAssertEqual(entry.summary.details, reason.map { ["Causa: \($0)"] } ?? [])
            XCTAssertEqual(entry.summary.counts["undoIssues"], nil)
            XCTAssertThrowsError(try history.undo(recordID: id))
        }
    }

    func testSummariesSavedByThePreviousVersionAreRebuiltOnce() throws {
        let database = try SQLiteDatabase(url: root.appendingPathComponent("b.sqlite"))
        let repository = try HistoryRepository(database: database)
        let id = UUID()
        try repository.add(.init(id: id, moduleID: "m", kind: "k", baseFolder: nil, status: .completed, undoAvailable: false, payload: Data("p".utf8)))
        try database.execute("UPDATE operation_history SET summary = ? WHERE id = ?", bindings: [
            .blob(Data(#"{"title":"viejo","subtitle":"","details":[],"counts":{}}"#.utf8)), .text(id.uuidString)])
        var builds = 0
        for _ in 0..<2 {
            let record = try XCTUnwrap(repository.summaries { _ in
                builds += 1
                return .init(title: "nuevo", subtitle: "", outcome: .init(succeeded: 1, failed: 1))
            }.first)
            XCTAssertEqual(record.summary?.title, "nuevo")
            XCTAssertEqual(record.statusText, "Completada con errores: 1 correcta, 1 fallida")
        }
        XCTAssertEqual(builds, 1)
    }
}
