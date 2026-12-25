import XCTest
@testable import CleanerModule
import ZEUVECore
import ZEUVEStorage
import ZEUVEOperations

/// Pide cancelar durante el elemento indicado, como quien pulsa el botón a mitad.
private final class CancellingMutator: CleanerFileMutating, @unchecked Sendable {
    let trash: URL, coordinator: OperationCoordinator, limit: Int
    private let lock = NSLock(); private var count = 0
    init(trash: URL, coordinator: OperationCoordinator, limit: Int) { self.trash = trash; self.coordinator = coordinator; self.limit = limit }

    private func tick() {
        lock.lock(); count += 1; let reached = count == limit; lock.unlock()
        guard reached else { return }
        let done = DispatchSemaphore(value: 0)
        Task.detached { [coordinator] in
            if let id = await coordinator.current()?.id { try? await coordinator.requestCancellation(id: id) }
            done.signal()
        }
        done.wait()
    }
    func moveToTrash(_ url: URL) throws -> URL {
        let target = trash.appendingPathComponent(url.lastPathComponent)
        try FileManager.default.moveItem(at: url, to: target); tick(); return target
    }
    func removePermanently(_ url: URL) throws { try FileManager.default.removeItem(at: url); tick() }
    func restore(_ trashURL: URL, to originalURL: URL) throws { try FileManager.default.moveItem(at: trashURL, to: originalURL); tick() }
}

final class CleanerTruthfulResultsTests: XCTestCase {
    private var root: URL!
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Trash"), withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    private func plan(_ count: Int) throws -> CleanerRemovalPlan {
        try .init(candidates: (0..<count).map { index in
            let file = root.appendingPathComponent("cache-\(index)")
            try Data("contenido \(index)".utf8).write(to: file)
            return CleanerCandidate(url: file, category: .cache, evidences: [], confidence: .high, status: .probableResidue, risk: .low,
                                    consequence: "", selected: true, fingerprint: CleanerFileInspection.fingerprint(at: file))
        })
    }

    func testCancelledCleaningAndRestorationCountWhatWasLeft() async throws {
        let database = try SQLiteDatabase(url: root.appendingPathComponent("a.sqlite"))
        let repository = try CleanerRepository(database: database), history = try HistoryRepository(database: database)
        let coordinator = OperationCoordinator()
        let trash = root.appendingPathComponent("Trash")
        let output = try await CleanerExecutionService(
            coordinator: coordinator, cleanerRepository: repository, history: history,
            mutator: CancellingMutator(trash: trash, coordinator: coordinator, limit: 37)
        ).execute(plan: plan(100), mode: .trash)
        XCTAssertEqual(output.summary.outcome, .init(succeeded: 37, unprocessed: 63))
        XCTAssertEqual(output.summary.outcome.selected, 100)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: trash.path).count, 37)

        let service = GlobalHistoryService(repository: history)
        let entry = try XCTUnwrap(service.entries(manifests: [], presenters: [CleanerHistoryPresenter()]).first)
        XCTAssertEqual(entry.record.status, .cancelled)
        XCTAssertEqual(entry.record.statusText, "Cancelada: 37 completados, 63 sin procesar")
        XCTAssertTrue(entry.presentation.subtitle.contains("63 sin procesar"))

        func undo(_ limit: Int) -> CleanerUndoService {
            CleanerUndoService(coordinator: coordinator, repository: repository, history: history,
                               mutator: CancellingMutator(trash: trash, coordinator: coordinator, limit: limit), trashRoots: [trash])
        }
        let first = try await undo(10).undo(historyID: output.historyID).summary
        XCTAssertEqual([first.restoredCount, first.unprocessedCount], [10, 27])
        let second = try await undo(1_000).undo(historyID: output.historyID).summary
        XCTAssertEqual([second.restoredCount, second.unprocessedCount], [27, 0])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: trash.path).count, 0)
        XCTAssertEqual(try history.record(id: output.historyID)?.status, .undone)
    }

    func testCancellingAfterTheLastItemIsStillCompleted() async throws {
        let history = try HistoryRepository(database: SQLiteDatabase(url: root.appendingPathComponent("a.sqlite")))
        let coordinator = OperationCoordinator()
        let output = try await CleanerExecutionService(
            coordinator: coordinator, cleanerRepository: nil, history: history,
            mutator: CancellingMutator(trash: root, coordinator: coordinator, limit: 3)
        ).execute(plan: plan(3), mode: .permanent)
        XCTAssertEqual(output.summary.unprocessedCount, 0)
        XCTAssertEqual(try history.record(id: output.historyID)?.status, .completed)
    }

    func testRecordsFromPreviousVersionsRemainReadable() throws {
        let old = Data(#"{"kind":"cleaning","removed":1,"skipped":0,"failed":2,"logicalBytes":5,"undoAvailable":false}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(CleanerHistoryPayload.self, from: old).outcome, .init(succeeded: 1, failed: 2))
    }

    func testSingleFilesHaveSizeAndAllocatedSizeDoesNotBreakOldUndoItems() throws {
        let file = root.appendingPathComponent("instalador.dmg")
        try Data(repeating: 1, count: 10_000).write(to: file)
        let size = CleanerFileInspection.recursiveSize(at: file)
        XCTAssertEqual(size.logical, 10_000)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(size.allocated), 10_000)
        let current = try XCTUnwrap(CleanerFileInspection.fingerprint(at: file))
        XCTAssertNotNil(current.allocatedSize)
        let stored = CleanerFileFingerprint(isDirectory: false, isSymbolicLink: false, logicalSize: 10_000, allocatedSize: nil,
                                            modificationDate: current.modificationDate, inode: current.inode)
        XCTAssertEqual(current, stored)
    }

    func testLaunchItemOnDisconnectedVolumeIsNotOfferedForRemoval() throws {
        let agents = root.appendingPathComponent("LaunchAgents"), volumes = root.appendingPathComponent("Volumes")
        for url in [agents, volumes.appendingPathComponent("Conectado")] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        for (name, volume) in [("ausente", "Externo"), ("roto", "Conectado")] {
            let object = ["Label": name, "Program": volumes.appendingPathComponent("\(volume)/App.app/agente").path]
            try PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0).write(to: agents.appendingPathComponent(name + ".plist"))
        }
        let result = CleanerLaunchItemScanner(roots: [agents], volumesRoot: volumes).scan().candidates
        let missing = try XCTUnwrap(result.first { $0.url.lastPathComponent == "ausente.plist" })
        XCTAssertEqual([missing.confidence.rawValue, missing.status.rawValue], ["low", "applicationUnavailable"])
        XCTAssertFalse(CleanerPlanner.canSelect(missing))
        let broken = try XCTUnwrap(result.first { $0.url.lastPathComponent == "roto.plist" })
        XCTAssertEqual([broken.confidence.rawValue, broken.status.rawValue], ["high", "possibleResidue"])
    }
}
