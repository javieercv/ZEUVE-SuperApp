import Foundation
import XCTest
import ZEUVECore
import ZEUVEStorage
@testable import OrganizerModule

final class OrganizerHistoryListTests: OrganizerTestCase {
    func testOrganizer101AndGlobal500AreLightAndShareTheSameCachedSummary() throws {
        let db = try SQLiteDatabase(url: root.appendingPathComponent("history.sqlite"))
        let repo = try HistoryRepository(database: db)
        let history = OrganizerHistoryService(repository: repo)
        let execution = OrganizerExecutionResult(operationID: UUID(), baseFolder: root, moved: 12, skipped: 3,
            renamed: 2, createdDirectories: [root.appendingPathComponent("created")], operations: [],
            startedAt: Date(), finishedAt: Date())
        let payload = try JSONEncoder().encode(OrganizerHistoryPayload(execution: execution))
        for _ in 0..<500 {
            try repo.add(.init(moduleID: organizerModuleIdentifier, kind: "organize", baseFolder: root.path,
                status: .completed, undoAvailable: false, payload: payload))
        }
        let organizer = try history.entries(limit: 101)
        XCTAssertEqual(organizer.count, 101)
        XCTAssertTrue(organizer.allSatisfy { $0.record.payload.isEmpty })
        let global = try GlobalHistoryService(repository: repo).entries(manifests: [], presenters: [ListSummaryPresenter()], limit: 500)
        XCTAssertEqual(global.count, 500)
        XCTAssertTrue(global.allSatisfy { $0.record.payload.isEmpty })
        XCTAssertEqual(try db.query("SELECT COUNT(*) AS count FROM operation_history WHERE summary IS NOT NULL")[0].integer("count"), 500)
        for entry in try history.entries(limit: 500) {
            XCTAssertEqual(entry.summary.counts["moved"], 12)
            XCTAssertEqual(entry.summary.counts["skipped"], 3)
            XCTAssertEqual(entry.summary.counts["renamed"], 2)
            XCTAssertEqual(entry.summary.counts["folders"], 1)
            XCTAssertEqual(try history.detail(recordID: entry.id).execution.moved, 12)
            XCTAssertEqual(try repo.record(id: entry.id)?.payload, payload)
        }
    }
}

private struct ListSummaryPresenter: ModuleHistorySummaryPresenter {
    let moduleID = organizerModuleIdentifier
    func summary(for record: OperationHistoryRecord) -> OperationHistorySummary? {
        guard let value = try? JSONDecoder().decode(OrganizerHistoryPayload.self, from: record.payload) else { return nil }
        return OrganizerHistoryService.summary(value)
    }
    func presentation(for record: OperationHistoryRecord) -> ModuleHistoryPresentation {
        guard let value = summary(for: record) else { return .init(title: "invalid fixture", subtitle: "") }
        return .init(title: value.title, subtitle: value.subtitle, details: value.details, outputFolder: value.outputFolder)
    }
}
