import Foundation
import XCTest
import ZEUVECore
import ZEUVEStorage
import UniversalDownloaderModule
import ChatAnalyzerModule
import UniversalConverterModule
import InstagramFollowersModule
import MultimediaInspectorModule
import CleanerModule

final class HistoryPresentationParityTests: OrganizerTestCase {
    func testAllSixOtherModulesKeepExactlyTheirPresentationAfterSummaryBackfillAndUpdate() throws {
        let database = try SQLiteDatabase(url: root.appendingPathComponent("parity.sqlite"))
        let repository = try HistoryRepository(database: database)
        let global = GlobalHistoryService(repository: repository)
        let converterPlan = ConversionPlan(revision: 1, items: [], outputFolder: root, options: .init(),
            warnings: [], estimatedOutputBytes: nil, containsArchiveEntries: false)
        let converterResult = UniversalConverterResult(operationID: UUID(), startedAt: Date(), outputFolder: root,
            items: [.init(sourceNames: ["fixture"], status: .completed, outputURLs: [root.appendingPathComponent("fixture.pdf")])])
        let converter = try JSONEncoder().encode(UniversalConverterHistoryPayload(result: converterResult, plan: converterPlan))
        let fixtures: [(any ModuleHistoryPresenter, Data)] = [
            (UniversalDownloadHistoryPresenter(), Data(#"{"title":"Fixture","canonicalIDs":["id"],"contentType":"contenido","mode":"video","formatSummary":"MP4","completed":2,"skipped":1,"failed":1,"durationSeconds":1,"wasCancelled":false,"errorReferences":["QA-1"]}"#.utf8)),
            (ChatAnalyzerHistoryPresenter(), try JSONEncoder().encode(ChatAnalyzerHistoryPayload(sourceCount: 1,
                platforms: ["WhatsApp"], processedFiles: 2, htmlPages: 0, messages: 50, participants: 3,
                warningCount: 1, durationSeconds: 2, cancelled: false))),
            (UniversalConverterHistoryPresenter(), converter),
            (InstagramFollowersHistoryPresenter(), try JSONEncoder().encode(InstagramFollowersHistoryPayload(inputType: .jsonFiles,
                followerFileCount: 2, followingCount: 10, followerCount: 8, notFollowingBackCount: 4,
                followersNotFollowedCount: 2, mutualCount: 6, warningCount: 1, durationSeconds: 3, exported: false))),
            (MultimediaInspectorHistoryPresenter(), try JSONEncoder().encode(MultimediaInspectorHistoryPayload(kind: "remux",
                container: "mkv", audioTracks: 3, subtitleTracks: 2, convertedSubtitleTracks: 1, durationSeconds: 4,
                chapterCount: 3, attachmentsAdded: 1, attachmentsRemoved: 2, metadataFieldsChanged: 4))),
            (CleanerHistoryPresenter(), Data(#"{"kind":"clean","removed":5,"skipped":2,"failed":1,"logicalBytes":1048576,"undoAvailable":true}"#.utf8)),
        ]
        for (presenter, payload) in fixtures {
            let record = OperationHistoryRecord(moduleID: presenter.moduleID, kind: "fixture", baseFolder: root.path,
                status: .completed, undoAvailable: false, payload: payload)
            try repository.add(record)
            let expected = presenter.presentation(for: record)
            // Assert actual decoding rather than accidentally comparing two fallbacks.
            XCTAssertNotEqual(expected.title, "fixture")
            let first = try XCTUnwrap(global.entries(manifests: [], presenters: [presenter], moduleID: presenter.moduleID).first)
            XCTAssertEqual(first.presentation, expected)
            XCTAssertTrue(first.record.payload.isEmpty)
            XCTAssertEqual(try repository.record(id: record.id)?.payload, payload)
            let cached = try XCTUnwrap(global.entries(manifests: [], presenters: [presenter], moduleID: presenter.moduleID).first)
            XCTAssertEqual(cached.presentation, expected)
            try repository.updateUndoState(id: record.id, status: .cancelled, undoAvailable: false, payload: payload)
            let updated = try XCTUnwrap(repository.record(id: record.id))
            let refreshed = try XCTUnwrap(global.entries(manifests: [], presenters: [presenter], moduleID: presenter.moduleID).first)
            XCTAssertEqual(refreshed.presentation, presenter.presentation(for: updated))
        }
    }
}
