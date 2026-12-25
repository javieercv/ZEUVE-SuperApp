import XCTest
import ZEUVECore
import ZEUVEStorage
@testable import UniversalDownloaderModule

final class DownloadTruthfulHistoryTests: XCTestCase {
    private var root: URL!
    private var repository: HistoryRepository!
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        repository = try HistoryRepository(database: SQLiteDatabase(url: root.appendingPathComponent("a.sqlite")))
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    private func result(_ items: [(String, DownloadItemResultStatus)], planned: Int? = nil, cancelled: Bool = false) -> UniversalDownloadResult {
        .init(id: UUID(), startedAt: Date(), outputFolder: root, mode: .video, formatSummary: "",
              items: items.map { .init(canonicalID: $0.0, title: $0.0, status: $0.1) }, wasCancelled: cancelled, plannedCount: planned)
    }

    func testOnlyPublishedItemsAreRememberedEvenWhenCancelled() throws {
        let service = UniversalDownloadHistoryService(repository: repository)
        let mixed = try service.save(result([("bien", .completed), ("mal", .failed), ("omitido", .skipped)]))
        let cancelled = try service.save(result([("antes", .completed), ("durante", .cancelled)], planned: 5, cancelled: true))
        let failed = try service.save(result([("nada", .failed)]))
        XCTAssertEqual(try service.downloadedCanonicalIDs(), ["bien", "antes"])
        XCTAssertEqual([mixed.status, cancelled.status, failed.status], [.completed, .cancelled, .failed])
        let payload = try JSONDecoder().decode(UniversalDownloadHistoryPayload.self, from: cancelled.payload)
        XCTAssertEqual(payload.outcome, .init(succeeded: 1, unprocessed: 4))
    }

    func testOldRecordsWithFailuresAreNotTrustedAndCompleteOnesAre() throws {
        let service = UniversalDownloadHistoryService(repository: repository)
        for (id, failed) in [("antiguo-completo", 0), ("antiguo-dudoso", 1)] {
            let data = try JSONSerialization.data(withJSONObject: [
                "title": "t", "canonicalIDs": [id], "contentType": "lote", "mode": "video", "formatSummary": "", "completed": 1,
                "skipped": 0, "failed": failed, "durationSeconds": 1, "wasCancelled": false, "errorReferences": [],
            ] as [String: Any])
            try repository.add(.init(moduleID: universalDownloaderModuleIdentifier, kind: "download-video", baseFolder: nil,
                                     status: .completed, undoAvailable: false, payload: data))
        }
        XCTAssertEqual(try service.downloadedCanonicalIDs(), ["antiguo-completo"])
    }
}
