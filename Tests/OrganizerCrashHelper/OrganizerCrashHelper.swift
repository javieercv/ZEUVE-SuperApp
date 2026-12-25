import Foundation
import Darwin
import OrganizerModule
import ZEUVECore
import ZEUVEStorage
import ZEUVEOperations

// A real process with a pipe barrier. The parent waits for READY, then sends
// SIGKILL or releases the barrier; no timing assumptions or fixed sleeps.
@main
struct OrganizerCrashHelper {
    static func main() async {
        let args = CommandLine.arguments
        guard args.count == 6, let id = UUID(uuidString: args[4]) else { exit(64) }
        let mode = args[1]
        let barrier = args[5]
        do {
            let database = try SQLiteDatabase(url: URL(fileURLWithPath: args[2]))
            let repository = try HistoryRepository(database: database)
            let journal = try repository.journalRepository()
            let history = OrganizerHistoryService(repository: repository)
            if mode == "listOrganizer" || mode == "listGlobal" {
                var before = rusage()
                getrusage(RUSAGE_SELF, &before)
                let start = Date()
                let count: Int
                let payloadBytes: Int
                if mode == "listOrganizer" {
                    let entries = try history.entries()
                    count = entries.count
                    payloadBytes = entries.reduce(0) { $0 + $1.record.payload.count }
                } else {
                    let entries = try GlobalHistoryService(repository: repository).entries(manifests: [], presenters: [SummaryPresenter()])
                    count = entries.count
                    payloadBytes = entries.reduce(0) { $0 + $1.record.payload.count }
                }
                var after = rusage()
                getrusage(RUSAGE_SELF, &after)
                send("MEMORY \(after.ru_maxrss - before.ru_maxrss) \(Date().timeIntervalSince(start)) \(count) \(payloadBytes)")
            } else if mode == "organize" {
                let plan = try OrganizerPlanner().buildPlan(folder: URL(fileURLWithPath: args[3]))
                let receipt = try history.execute(plan: plan, operationID: id, checkpoint: { checkpoint in
                    let name: String
                    switch checkpoint {
                    case .beforePlan: name = "beforePlan"
                    case .planSaved: name = "planSaved"
                    case .moved(let count): name = "move\(count)"
                    case .beforeHistory: name = "beforeHistory"
                    }
                    pauseIfNeeded(name, barrier: barrier)
                })
                if let error = receipt.historyError { throw error }
                send("DONE \(receipt.execution.moved)")
            } else if mode == "undo" {
                let result = try history.undo(recordID: id, progress: {
                    pauseIfNeeded("restore\($0.completed)", barrier: barrier)
                })
                send("DONE \(result.restored) \(result.movedThisAttempt)")
            } else if mode == "recover" {
                let service = OrganizerRecoveryService(journal: journal, coordinator: OperationCoordinator())
                let result = try await service.restore(operationID: id, progress: {
                    pauseIfNeeded("restore\($0.completed)", barrier: barrier)
                })
                send("DONE \(result.restored)")
            } else { exit(64) }
        } catch OrganizerJournalError.busy {
            send("BUSY")
            exit(2)
        } catch {
            send("ERROR \(String(reflecting: type(of: error)))")
            exit(1)
        }
    }

    static func send(_ line: String) { FileHandle.standardOutput.write(Data((line + "\n").utf8)) }

    static func pauseIfNeeded(_ name: String, barrier: String) {
        guard name == barrier else { return }
        send("READY \(name)")
        _ = try? FileHandle.standardInput.read(upToCount: 1)
    }
}

private struct SummaryPresenter: ModuleHistorySummaryPresenter {
    let moduleID = organizerModuleIdentifier
    func summary(for record: OperationHistoryRecord) -> OperationHistorySummary? {
        guard let payload = try? JSONDecoder().decode(OrganizerHistoryPayload.self, from: record.payload) else { return nil }
        return OrganizerHistoryService.summary(payload)
    }
    func presentation(for record: OperationHistoryRecord) -> ModuleHistoryPresentation {
        let value = summary(for: record)!
        return .init(title: value.title, subtitle: value.subtitle, details: value.details, outputFolder: value.outputFolder)
    }
}
