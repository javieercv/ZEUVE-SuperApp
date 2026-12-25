import Foundation
import XCTest
@testable import ZEUVEEngines

final class ExternalProcessConcurrencyTests: XCTestCase {
    func testCancellingOneProcessNeverStopsTheNextOne() async throws {
        // Ocho ejecutores a la vez para que las tareas de cancelación compitan de verdad.
        let stopped = await withTaskGroup(of: Int.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    let runner = ExternalProcessRunner()
                    var stopped = 0
                    for _ in 0..<40 {
                        let first = Task {
                            try await runner.run(.init(executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["0.01"]))
                        }
                        try? await Task.sleep(for: .milliseconds(Int.random(in: 8...16)))
                        first.cancel()
                        _ = await first.result
                        do { _ = try await runner.run(.init(executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["0.01"])) }
                        catch { stopped += 1 }
                    }
                    return stopped
                }
            }
            return await group.reduce(0, +)
        }
        XCTAssertEqual(stopped, 0, "Procesos detenidos por una cancelación ajena")
    }

    /// Los procesos en marcha no pueden ocupar los hilos compartidos: el resto de la app se pararía.
    func testManyRunningProcessesDoNotStallOtherWork() async throws {
        let started = ContinuousClock.now
        let processes = (0..<32).map { _ in
            Task { try await ExternalProcessRunner().run(.init(executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["2"])) }
        }
        // Si los hilos están ocupados, ni siquiera esta pausa puede volver antes de que terminen.
        try await Task.sleep(for: .milliseconds(300))
        let resumedAfter = started.duration(to: .now)
        for process in processes {
            let result = try await process.value
            XCTAssertTrue(result.succeeded)
        }
        XCTAssertLessThan(resumedAfter, .milliseconds(1_500), "El resto del trabajo ha esperado a los procesos externos")
    }
}
