import Foundation
import Testing
import ZEUVECore
import ZEUVEOperations
@testable import UniversalConverterModule

private struct ConverterWorkspaceFailure: Error, Equatable {
    let token: UUID
}

@Test(arguments: [false, true])
func converterWorkspaceFailureReleasesOperationAndPreservesError(cancellation: Bool) async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("converter-workspace-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let source = root.appendingPathComponent("input.csv")
    try Data("a,b\n1,2".utf8).write(to: source)
    let scan = try await ConverterInputScanner().scan(urls: [source])
    var options = ConverterOperationOptions()
    options.targetFormat = .csv
    let plan = try await ConversionPlanner().plan(inputs: scan.items, outputFolder: root, options: options, revision: 1)
    let coordinator = OperationCoordinator()
    let failure = ConverterWorkspaceFailure(token: UUID())
    let service = UniversalConverterExecutionService(
        coordinator: coordinator, history: nil, logger: nil, engineLocator: nil,
        workspaceFactory: { _ in
            if cancellation { throw CancellationError() }
            throw failure
        }
    )
    do {
        _ = try await service.execute(plan)
        Issue.record("Se esperaba el fallo de creación del workspace")
    } catch {
        if cancellation { #expect(error is CancellationError) }
        else { #expect(error as? ConverterWorkspaceFailure == failure) }
    }
    #expect(await coordinator.current() == nil)
    let next = try await coordinator.begin(moduleID: "test", name: "Siguiente operación")
    await service.cancel()
    #expect(await coordinator.current()?.status == .running)
    try await coordinator.finish(id: next)
    #expect(try Data(contentsOf: source) == Data("a,b\n1,2".utf8))
}
