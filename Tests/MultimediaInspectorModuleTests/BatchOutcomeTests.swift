import XCTest
@testable import MultimediaInspectorModule
import ZEUVECore
import ZEUVEStorage

final class BatchOutcomeTests: XCTestCase {
    func testBatchHistoryDistinguishesTotalFailurePartialFailureAndCancellation() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = try HistoryRepository(database: SQLiteDatabase(url: root.appendingPathComponent("a.sqlite")))
        let service = MultimediaInspectorHistoryService(repository: repository)
        let cases: [([Int], String)] = [
            ([0, 0, 0, 3, 0], "Fallida"), ([1, 1, 0, 1, 0], "Completada con errores: 2 correctas, 1 fallida"),
            ([1, 0, 0, 0, 2], "Cancelada: 1 completado, 2 sin procesar"), ([2, 1, 0, 0, 0], "Completada"),
        ]
        for (index, (n, text)) in cases.enumerated() {
            let id = UUID()
            let summary = MultimediaBatchRunSummary(total: n.reduce(0, +), completed: n[0], warnings: n[1], skipped: n[2], failed: n[3],
                                                    cancelled: n[4], reportsGenerated: 0, spectrogramsGenerated: 0, durationSeconds: 1)
            try service.saveBatch(id: id, summary: summary, startedAt: Date(), finishedAt: Date().addingTimeInterval(Double(index)))
            let entry = try XCTUnwrap(GlobalHistoryService(repository: repository)
                .entries(manifests: [], presenters: [MultimediaInspectorHistoryPresenter()]).first { $0.id == id })
            XCTAssertEqual(entry.record.statusText, text)
        }
    }
}
