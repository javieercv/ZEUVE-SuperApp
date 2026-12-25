import Foundation
import XCTest
@testable import ZEUVEStorage
import ZEUVECore

final class JournalStorageTests: XCTestCase {
    private var directory: URL!
    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("ZEUVE-JournalStorage-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: directory) }

    func testVersionThreeMigratesAdditivelyWithoutRewritingPayloadsAndOldProjectionStillWorks() throws {
        let database = try SQLiteDatabase(url: directory.appendingPathComponent("v3.sqlite"))
        let repository = try HistoryRepository(database: database)
        let record = OperationHistoryRecord(moduleID: "fixture", kind: "old", baseFolder: nil,
            status: .completed, undoAvailable: false, payload: Data([0, 1, 2, 255]))
        try repository.add(record)
        // Recreate the exact v3 table shape, including the original migration marker.
        try database.execute("ALTER TABLE operation_history DROP COLUMN summary")
        try database.execute("DROP TABLE organizer_journal")
        try database.execute("DELETE FROM schema_migrations WHERE version = 4")
        XCTAssertEqual(try database.query("SELECT MAX(version) AS version FROM schema_migrations")[0].integer("version"), 3)
        let before = try database.query("SELECT payload FROM operation_history")[0].blob("payload")
        try StorageMigrations.migrate(database)
        try StorageMigrations.migrate(database)
        XCTAssertEqual(try database.query("SELECT MAX(version) AS version FROM schema_migrations")[0].integer("version"), 4)
        XCTAssertEqual(try repository.record(id: record.id)?.payload, before)
        XCTAssertNil(try repository.record(id: record.id)?.summary)
        // The INSERT/SELECT used by the previous version still opens the migrated DB.
        try database.execute("INSERT INTO operation_history(id,module_id,kind,base_folder,created_at,status,undo_available,payload) SELECT 'old-app',module_id,kind,base_folder,created_at,status,undo_available,payload FROM operation_history WHERE id = ?", bindings: [.text(record.id.uuidString)])
        XCTAssertEqual(try database.query("SELECT payload FROM operation_history WHERE id = 'old-app'")[0].blob("payload"), before)
    }

    func testDurableTransactionUsesFullOutsideBeginAndRestoresAfterFailure() throws {
        let database = try SQLiteDatabase(url: directory.appendingPathComponent("durable.sqlite"))
        try database.execute("PRAGMA synchronous = NORMAL")
        try database.execute("PRAGMA fullfsync = OFF")
        enum FixtureError: Error { case expected }
        XCTAssertThrowsError(try database.durableTransaction {
            XCTAssertEqual(try database.query("PRAGMA synchronous")[0].integer("synchronous"), 2)
            XCTAssertEqual(try database.query("PRAGMA fullfsync")[0].integer("fullfsync"), 1)
            throw FixtureError.expected
        })
        XCTAssertEqual(try database.query("PRAGMA synchronous")[0].integer("synchronous"), 1)
        XCTAssertEqual(try database.query("PRAGMA fullfsync")[0].integer("fullfsync"), 0)
        try database.durableTransaction { try database.execute("CREATE TABLE fixture (id INTEGER)") }
        XCTAssertEqual(try database.query("PRAGMA synchronous")[0].integer("synchronous"), 1)
    }

    func testLightListsOf101And500BackfillOnlyOnceAndDoNotAlterPayloads() throws {
        let db = try SQLiteDatabase(url: directory.appendingPathComponent("list.sqlite"))
        let repository = try HistoryRepository(database: db)
        let payload = Data(repeating: 88, count: 16_384)
        for _ in 0..<500 {
            try repository.add(.init(moduleID: "fixture", kind: "fixture", baseFolder: nil,
                status: .completed, undoAvailable: false, payload: payload))
        }
        var built = 0
        let first = try repository.summaries(limit: 101) { record in
            built += 1
            XCTAssertEqual(record.payload, payload)
            return .init(title: "Fixture", subtitle: "1")
        }
        XCTAssertEqual(first.count, 101)
        XCTAssertEqual(built, 101)
        XCTAssertTrue(first.allSatisfy { $0.payload.isEmpty })
        let second = try repository.summaries(limit: 500) { _ in built += 1; return .init(title: "Fixture", subtitle: "1") }
        XCTAssertEqual(second.count, 500)
        XCTAssertEqual(built, 500)
        XCTAssertTrue(second.allSatisfy { $0.payload.isEmpty })
        _ = try repository.summaries(limit: 500) { _ in XCTFail("No debe decodificar otra vez"); return .init(title: "", subtitle: "") }
        XCTAssertEqual(try db.query("SELECT COUNT(*) AS count FROM operation_history WHERE length(payload) = 16384")[0].integer("count"), 500)
    }

    func testDeleteResolvedAndDeleteByIDKeepJournalsAndRemoveCleanerReferencesAtomically() throws {
        let db = try SQLiteDatabase(url: directory.appendingPathComponent("delete.sqlite"))
        let repository = try HistoryRepository(database: db)
        let journal = try repository.journalRepository()
        let resolved = OperationHistoryRecord(moduleID: "cleaner", kind: "clean", baseFolder: nil,
            status: .undone, undoAvailable: false, payload: Data())
        let pending = OperationHistoryRecord(moduleID: "fixture", kind: "organize", baseFolder: nil,
            status: .failed, undoAvailable: false, payload: Data())
        let undoable = OperationHistoryRecord(moduleID: "cleaner", kind: "clean", baseFolder: nil,
            status: .completed, undoAvailable: true, payload: Data())
        // El diario se guarda siempre antes que el historial y rechaza un identificador ya usado.
        try journal.savePlan(id: pending.id, baseFolder: directory, createdAt: Date(), payload: Data([1]))
        for record in [resolved, pending, undoable] {
            try repository.add(record)
            try db.execute("INSERT INTO cleaner_undo_items VALUES(?, ?, 'fixture', 'fixture', X'01', 'fixture')",
                           bindings: [.text(UUID().uuidString), .text(record.id.uuidString)])
        }
        try repository.deleteResolved()
        XCTAssertNil(try repository.record(id: resolved.id))
        XCTAssertNotNil(try repository.record(id: pending.id))
        XCTAssertNotNil(try repository.record(id: undoable.id))
        XCTAssertNotNil(try journal.record(id: pending.id))
        XCTAssertThrowsError(try repository.delete(id: pending.id))
        try repository.delete(id: undoable.id)
        XCTAssertEqual(try db.query("SELECT COUNT(*) AS count FROM cleaner_undo_items")[0].integer("count"), 1)
        XCTAssertEqual(try db.query("SELECT COUNT(*) AS count FROM cleaner_undo_items c LEFT JOIN operation_history h ON c.operation_id = h.id WHERE h.id IS NULL")[0].integer("count"), 0)
    }
}
