import XCTest
@testable import ChatAnalyzerModule
import ZEUVECore
import ZEUVEStorage
import ZEUVEOperations

final class InterruptedHistoryTests: XCTestCase {
    private final class Warnings: @unchecked Sendable {
        private let lock = NSLock(); private var values: [String] = []
        func add(_ value: String) { lock.lock(); values.append(value); lock.unlock() }
        var all: [String] { lock.lock(); defer { lock.unlock() }; return values }
    }

    func testFailedAnalysisWarnsWhenItsRecordCannotBeSaved() async throws {
        for broken in [false, true] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let database = try SQLiteDatabase(url: root.appendingPathComponent("a.sqlite"))
            let repository = try HistoryRepository(database: database)
            if broken { try database.execute("CREATE TRIGGER qa BEFORE INSERT ON operation_history BEGIN SELECT RAISE(ABORT, 'qa'); END") }
            let file = root.appendingPathComponent("chat.txt")
            try Data("[7/2/25, 10:00] Ana: hola\n".utf8).write(to: file)
            let input = ChatInput(url: file, kind: .whatsappText, estimatedPlatform: .whatsapp, fingerprint: try .read(file))
            try FileManager.default.removeItem(at: file)
            let warnings = Warnings()
            let service = ChatAnalyzerService(coordinator: OperationCoordinator(), history: .init(repository: repository), logger: nil,
                                              workspaceBaseDirectory: root.appendingPathComponent("w"))
            do {
                _ = try await service.analyze(.init(inputs: [input], settings: .init())) { warnings.add($0) }
                XCTFail("El archivo no existe")
            } catch {}
            XCTAssertEqual(warnings.all.count, broken ? 1 : 0)
            XCTAssertEqual(try repository.records(moduleID: chatAnalyzerModuleIdentifier, limit: 5).map(\.status), broken ? [] : [.failed])
        }
    }
}
