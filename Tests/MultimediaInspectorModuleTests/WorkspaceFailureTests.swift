import Foundation
import Testing
import ZEUVECore
import ZEUVEEngines
import ZEUVEOperations
@testable import MultimediaInspectorModule

private struct InspectorWorkspaceFailure: Error, Equatable {
    let token: UUID
}

// A harmless system executable satisfies diagnostics; no multimedia engine runs.
private func workspaceTestRegistry() throws -> EngineRegistry {
    let descriptors: [EngineDescriptor] = ["ffmpeg", "ffprobe"].map { name in
        .init(
            name: name, executable: "printf", relativePath: "bin/printf", version: "workspace-test",
            architecture: .arm64, sha256: String(repeating: "a", count: 64), source: "synthetic test",
            licenseFile: "bin/printf", purpose: "Workspace lifecycle test",
            diagnosticArguments: ["workspace-test"], size: 1, requirement: .required
        )
    }
    return try EngineRegistry(resourceRoot: URL(fileURLWithPath: "/usr"), manifest: .init(engines: descriptors))
}

@Test(arguments: ["edit", "attachment", "artwork"], [false, true])
func inspectorWorkspaceFailureReleasesOperation(serviceName: String, cancellation: Bool) async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("inspector-workspace-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let registry = try workspaceTestRegistry()
    let source = root.appendingPathComponent("source.mkv")
    try Data([1, 2, 3]).write(to: source)
    let fingerprint = try FileFingerprint.read(from: source)
    let output = root.appendingPathComponent("output.mkv")
    let coordinator = OperationCoordinator()
    let failure = InspectorWorkspaceFailure(token: UUID())
    let factory: @Sendable (UUID, String) throws -> MultimediaWorkspace = { _, _ in
        if cancellation { throw CancellationError() }
        throw failure
    }
    let cancel: () async -> Void
    let execute: () async throws -> Void
    switch serviceName {
    case "edit":
        let service = MultimediaEditService(
            coordinator: coordinator, engineRegistry: registry,
            history: .init(repository: nil), workspaceFactory: factory
        )
        let inspection = try MediaInspectionParser.decode(Data(#"{"streams":[]}"#.utf8))
        let plan = MediaEditPlan(
            originalURL: source, originalFingerprint: fingerprint, targetContainer: .mkv,
            audioTracks: [], subtitleTracks: [], removedOriginalStreamIndices: [], warnings: []
        )
        execute = { _ = try await service.execute(plan: plan, originalInspection: inspection, proposedOutput: output) }
        cancel = { await service.cancel() }
    case "attachment":
        let service = MultimediaAttachmentExtractionService(coordinator: coordinator, engineRegistry: registry, workspaceFactory: factory)
        execute = { _ = try await service.extract(inputURL: source, inputFingerprint: fingerprint, attachmentOrdinal: 0, proposedOutput: output) }
        cancel = { await service.cancel() }
    default:
        let service = MultimediaArtworkService(coordinator: coordinator, engineRegistry: registry, workspaceFactory: factory)
        execute = { _ = try await service.extract(inputURL: source, fingerprint: fingerprint, streamIndex: 0, proposedOutput: output) }
        cancel = { await service.cancel() }
    }
    do {
        try await execute()
        Issue.record("Se esperaba el fallo de creación del workspace")
    } catch {
        if cancellation {
            #expect(error as? MultimediaInspectorError == .cancelled, "Error real: \(error)")
        } else {
            #expect(error as? InspectorWorkspaceFailure == failure, "Error real: \(error)")
        }
    }
    #expect(await coordinator.current() == nil)
    let next = try await coordinator.begin(moduleID: "test", name: "Siguiente operación")
    await cancel()
    #expect(await coordinator.current()?.status == .running)
    try await coordinator.finish(id: next)
    #expect(!FileManager.default.fileExists(atPath: output.path))
    #expect(try Data(contentsOf: source) == Data([1, 2, 3]))
}
