import Foundation
import XCTest
import ZEUVECore
import ZEUVEStorage
@testable import OrganizerModule

final class OrganizerPerformanceTests: OrganizerTestCase {
    func testAddedCostBelowTenPercentAtTwoThousandFiles() throws { try compare(count: 2_000, rounds: 3) }
    func testAddedCostBelowTenPercentAtSixtyThousandFiles() throws { try compare(count: 60_000, rounds: 2) }

    // Medición opcional y solo válida en Release: en Debug domina el código sin optimizar.
    private func compare(count: Int, rounds: Int) throws {
        guard ProcessInfo.processInfo.environment["ZEUVE_ORGANIZER_BENCHMARK"] == "1" else {
            throw XCTSkip("Medición opcional; activar ZEUVE_ORGANIZER_BENCHMARK=1 en Release.")
        }
        let folder = root.appendingPathComponent("files")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for index in 0..<count { try Data("fixture-\(index)".utf8).write(to: folder.appendingPathComponent("\(index).pdf")) }
        let plan = try OrganizerPlanner().buildPlan(folder: folder)
        let db = try SQLiteDatabase(url: root.appendingPathComponent("history.sqlite"))
        let repository = try HistoryRepository(database: db)
        let journal = try repository.journalRepository()
        let history = OrganizerHistoryService(repository: repository)
        var baseline: [Double] = []
        var durable: [Double] = []
        // Alternate ordering across rounds, with the same files, fingerprints and
        // database. Include JSON encoding and history persistence on both sides.
        for round in 0..<rounds {
            for current in (round % 2 == 0 ? [false, true] : [true, false]) {
                let start = Date()
                let result: OrganizerExecutionResult
                if current {
                    result = try OrganizerExecutor(journal: journal).execute(plan: plan)
                    try history.save(result)
                } else {
                    result = try OrganizerBaselineExecutor().execute(plan: plan)
                    let payload = OrganizerHistoryPayload(execution: result)
                    try repository.add(.init(id: result.operationID, moduleID: organizerModuleIdentifier, kind: "organize",
                        baseFolder: folder.path, status: .completed, undoAvailable: true, payload: JSONEncoder().encode(payload)))
                }
                let elapsed = Date().timeIntervalSince(start)
                if current { durable.append(elapsed) } else { baseline.append(elapsed) }
                for item in result.operations { try FileManager.default.moveItem(at: item.destination, to: item.source) }
                for directory in result.createdDirectories.sorted(by: { $0.pathComponents.count > $1.pathComponents.count }) {
                    try FileManager.default.removeItem(at: directory)
                }
                try repository.delete(id: result.operationID)
            }
        }
        let old = baseline.sorted()[baseline.count / 2]
        let new = durable.sorted()[durable.count / 2]
        print("ORGANIZER_BENCH count=\(count) baseline=\(baseline) durable=\(durable) ratio=\(new / old)")
        XCTAssertLessThan(new / old, 1.10, "Durable plan must add less than ten percent; baseline is preserved from the original commit")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, count)
    }
}
