import Foundation

/// Recuento común de una operación. Los módulos conservan sus propios contratos;
/// esta regla solo decide el estado y su texto para que siempre digan lo mismo.
/// Invariante: seleccionados = correctos + omitidos + fallidos + sin procesar.
public struct OperationOutcome: Codable, Sendable, Equatable {
    public let succeeded: Int
    public let skipped: Int
    public let failed: Int
    public let unprocessed: Int

    public init(succeeded: Int, skipped: Int = 0, failed: Int = 0, unprocessed: Int = 0) {
        self.succeeded = max(0, succeeded)
        self.skipped = max(0, skipped)
        self.failed = max(0, failed)
        self.unprocessed = max(0, unprocessed)
    }

    /// Lo que no consta como correcto, omitido o fallido queda sin procesar.
    public init(selected: Int, succeeded: Int, skipped: Int, failed: Int) {
        self.init(succeeded: succeeded, skipped: skipped, failed: failed,
                  unprocessed: selected - succeeded - skipped - failed)
    }

    public var selected: Int { succeeded + skipped + failed + unprocessed }
    public var hasPartialFailure: Bool { succeeded > 0 && failed > 0 }

    /// Pedir la cancelación cuando ya no quedaba trabajo no convierte la operación en cancelada.
    public var status: OperationStatus {
        if unprocessed > 0 { return .cancelled }
        return failed > 0 && succeeded == 0 ? .failed : .completed
    }

    public func statusText(succeededWord: (one: String, many: String) = ("completado", "completados")) -> String {
        switch status {
        case .cancelled:
            var parts = ["\(succeeded) \(succeeded == 1 ? succeededWord.one : succeededWord.many)", "\(unprocessed) sin procesar"]
            if failed > 0 { parts.append("\(failed) \(failed == 1 ? "fallido" : "fallidos")") }
            return "Cancelada: " + parts.joined(separator: ", ")
        case .failed: return "Fallida"
        default:
            guard hasPartialFailure else { return "Completada" }
            return "Completada con errores: \(succeeded) \(succeeded == 1 ? "correcta" : "correctas"), \(failed) \(failed == 1 ? "fallida" : "fallidas")"
        }
    }
}

public extension OperationHistoryRecord {
    /// Corrige al mostrar los registros antiguos que guardaron «completada» sin aciertos.
    /// No modifica lo almacenado ni los estados propios de Deshacer.
    var displayStatus: OperationStatus {
        guard status == .completed, let outcome = summary?.outcome else { return status }
        return outcome.status
    }

    var statusText: String {
        switch displayStatus {
        case .completed: return summary?.outcome?.statusText() ?? "Completada"
        case .cancelled:
            guard let outcome = summary?.outcome, outcome.status == .cancelled else { return "Cancelada" }
            return outcome.statusText()
        case .failed: return "Fallida"
        case .undone: return "Deshecha"
        case .partiallyUndone: return "Deshecha en parte"
        case .undoUnavailable: return undoAvailable ? "Pendiente de deshacer" : "No se puede deshacer"
        case .queued, .running, .cancelling: return "Sin terminar"
        }
    }
}
