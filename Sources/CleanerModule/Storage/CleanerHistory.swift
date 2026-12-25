import Foundation
import ZEUVECore

public struct CleanerHistoryPayload: Codable, Sendable, Equatable {
    public let kind: String
    public let removed: Int
    public let skipped: Int
    public let failed: Int
    public let logicalBytes: Int64
    public let undoAvailable: Bool
    /// Ausente en registros anteriores a 0.22.6.0, que no guardaban lo pendiente.
    public var unprocessed: Int?

    public var outcome: OperationOutcome {
        .init(succeeded: removed, skipped: skipped, failed: failed, unprocessed: unprocessed ?? 0)
    }
}

public struct CleanerHistoryPresenter: ModuleHistoryPresenter {
    public let moduleID = cleanerModuleIdentifier
    public init() {}

    public func presentation(for record: OperationHistoryRecord) -> ModuleHistoryPresentation {
        guard let payload = try? JSONDecoder().decode(CleanerHistoryPayload.self, from: record.payload) else {
            return GenericModuleHistoryPresenter(moduleID: moduleID).presentation(for: record)
        }
        return .init(
            title: payload.kind == "uninstall" ? "Desinstalación asistida" : "Limpieza",
            subtitle: CleanerExecutionSummary.text(payload.outcome),
            details: [
                "Tamaño lógico procesado: \(ByteCountFormatter.string(fromByteCount: payload.logicalBytes, countStyle: .file))",
                payload.undoAvailable
                    ? "Deshacer disponible mientras los elementos sigan verificables en la Papelera."
                    : "Deshacer no disponible.",
            ],
            outcome: payload.outcome
        )
    }
}
