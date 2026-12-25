import XCTest
@testable import UniversalConverterModule
import ZEUVECore

/// Permite que devolver la versión anterior también falle.
private final class FailingReplacementFileManager: FileManager, @unchecked Sendable {
    let canRestore: Bool
    init(canRestore: Bool) { self.canRestore = canRestore; super.init() }
    override func moveItem(at srcURL: URL, to dstURL: URL) throws {
        if !canRestore, srcURL.lastPathComponent.hasPrefix(".zeuve-backup-") { throw CocoaError(.fileWriteNoPermission) }
        try super.moveItem(at: srcURL, to: dstURL)
    }
}

final class SafeReplacementTests: XCTestCase {
    private var root: URL!
    private var previousData: String?
    private var destination: URL { root.appendingPathComponent("video") }
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        // El registro de temporales nunca debe ser el de la app instalada.
        previousData = getenv("ZEUVE_DATA_DIR").map { String(cString: $0) }
        setenv("ZEUVE_DATA_DIR", root.appendingPathComponent("datos").path, 1)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        try Data("anterior".utf8).write(to: destination.appendingPathComponent("a.png"))
    }
    override func tearDownWithError() throws {
        if let previousData { setenv("ZEUVE_DATA_DIR", previousData, 1) } else { unsetenv("ZEUVE_DATA_DIR") }
        try FileManager.default.removeItem(at: root)
    }

    private func session() throws -> VisibleFrameOutputSession {
        let session = try XCTUnwrap(VisibleFrameOutputCoordinator().prepare(
            operationID: UUID(), relativePath: "video", outputRoot: root, policy: .replaceConfirmed,
            protectedCanonicalPaths: [], recordURL: root.appendingPathComponent("registro/r.json")))
        try Data("nuevo".utf8).write(to: session.workingURL.appendingPathComponent("b.png"))
        return session
    }
    /// La sustitución del sistema falla después de apartar la versión anterior.
    private func failReplacement(of session: VisibleFrameOutputSession, canRestore: Bool) throws {
        try ConverterSafeReplacement.replace(
            destination, with: session.workingURL, fileManager: FailingReplacementFileManager(canRestore: canRestore)
        ) { original, _, backupName in
            try FileManager.default.moveItem(at: original, to: original.deletingLastPathComponent().appendingPathComponent(backupName))
            throw CocoaError(.fileWriteNoPermission)
        }
    }
    private func hidden() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix(".zeuve-") }
    }

    func testFrameFolderIsReplacedWithoutLeftovers() throws {
        let result = try VisibleFrameOutputCoordinator().complete(session(), protectedCanonicalPaths: [])
        XCTAssertEqual(result.path, destination.standardizedFileURL.path)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: destination.path), ["b.png"])
        XCTAssertEqual(try hidden(), [])
    }

    func testFailedReplacementReturnsThePreviousFolder() throws {
        XCTAssertThrowsError(try failReplacement(of: session(), canRestore: true))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: destination.path), ["a.png"])
        XCTAssertEqual(try hidden(), [])
    }

    func testDoubleFailureSaysWhereThePreviousFolderIs() throws {
        let session = try session()
        XCTAssertThrowsError(try failReplacement(of: session, canRestore: false)) { error in
            let backup = root.appendingPathComponent((try? hidden().first) ?? "ninguna")
            XCTAssertTrue(error.localizedDescription.contains(backup.lastPathComponent), error.localizedDescription)
            XCTAssertTrue(FileManager.default.fileExists(atPath: backup.appendingPathComponent("a.png").path))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: session.workingURL.appendingPathComponent("b.png").path))
        // Al volver a abrir, la versión anterior regresa a su sitio.
        PublicationTemporaryRegistry.shared.cleanAbandoned()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: destination.path), ["a.png"])
    }

    func testPartialAndTotalFailuresHaveDifferentStatus() {
        func result(_ statuses: [ConverterItemResultStatus]) -> OperationOutcome {
            UniversalConverterResult(operationID: UUID(), startedAt: Date(), outputFolder: root,
                                     items: statuses.map { .init(sourceNames: ["a"], status: $0) }).outcome
        }
        XCTAssertEqual(result([.completed, .failed, .failed]).statusText(), "Completada con errores: 1 correcta, 2 fallidas")
        XCTAssertEqual(result([.failed, .failed]).status, .failed)
        XCTAssertEqual(result([.completed, .cancelled]).status, .cancelled)
    }
}
