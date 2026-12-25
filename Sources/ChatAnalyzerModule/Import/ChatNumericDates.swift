import Foundation

/// Decide si un archivo escribe las fechas como día/mes o mes/día a partir de las que no admiten duda.
struct ChatNumericDateEvidence {
    /// Fechas claras y unánimes que bastan para dejar de leer el archivo.
    static let decisiveCount = 16

    private(set) var dayFirst = 0
    private(set) var monthFirst = 0

    mutating func add(first: Int, second: Int, year: Int) {
        let asDayFirst = ChatNumericDate.isValid(day: first, month: second, year: year)
        let asMonthFirst = ChatNumericDate.isValid(day: second, month: first, year: year)
        if asDayFirst && !asMonthFirst { dayFirst += 1 }
        if asMonthFirst && !asDayFirst { monthFirst += 1 }
    }

    var isDecisive: Bool { max(dayFirst, monthFirst) >= Self.decisiveCount && min(dayFirst, monthFirst) == 0 }

    func resolved(fallback: AmbiguousNumericDateOrder) -> ChatNumericDateOrder {
        if dayFirst == monthFirst {
            return .init(order: fallback, source: dayFirst == 0 ? .settings : .mixed)
        }
        return .init(
            order: dayFirst > monthFirst ? .dayMonthYear : .monthDayYear,
            source: min(dayFirst, monthFirst) == 0 ? .file : .mixed
        )
    }
}

struct ChatNumericDateOrder {
    enum Source { case file, settings, mixed }
    let order: AmbiguousNumericDateOrder
    let source: Source

    /// Aviso para el resumen. `hasUncertainDates` indica si alguna fecha pudo leerse al revés.
    func warning(name: String, settings: AmbiguousNumericDateOrder, hasUncertainDates: Bool) -> ChatImportWarning? {
        switch source {
        case .settings:
            guard hasUncertainDates else { return nil }
            return .init(code: "ambiguous-dates", message: "Algunas fechas numéricas eran ambiguas y se interpretaron según el orden configurado.")
        case .mixed:
            guard hasUncertainDates else { return nil }
            return .init(code: "mixed-date-order", message: "«\(name)» mezcla fechas en orden día/mes y mes/día. Las dudosas se han leído como \(order.shortDescription).")
        case .file:
            guard order != settings else { return nil }
            return .init(code: "date-order-from-file", message: "Las fechas de «\(name)» están escritas como \(order.shortDescription) y se han leído así, aunque el ajuste indique \(settings.shortDescription).")
        }
    }
}

enum ChatNumericDate {
    static func fullYear(_ year: Int) -> Int { year < 100 ? year + (year >= 70 ? 1900 : 2000) : year }

    static func isValid(day: Int, month: Int, year: Int) -> Bool {
        guard (1...12).contains(month), day >= 1 else { return false }
        let leap = (year.isMultiple(of: 4) && !year.isMultiple(of: 100)) || year.isMultiple(of: 400)
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return day <= lengths[month - 1]
    }

    /// Devuelve `nil` si la fecha no existe en ninguno de los dos órdenes: nunca se desborda a otro mes.
    static func resolve(first: Int, second: Int, year: Int, using order: ChatNumericDateOrder) -> (day: Int, month: Int, uncertain: Bool)? {
        let preferred = order.order == .dayMonthYear ? (day: first, month: second) : (day: second, month: first)
        let preferredIsValid = isValid(day: preferred.day, month: preferred.month, year: year)
        let reversedIsValid = isValid(day: preferred.month, month: preferred.day, year: year)
        if preferredIsValid {
            return (preferred.day, preferred.month, order.source != .file && reversedIsValid && first != second)
        }
        // La única lectura posible contradice el orden del archivo. Sin orden propio es, simplemente, la correcta.
        guard reversedIsValid else { return nil }
        return (preferred.month, preferred.day, order.source != .settings)
    }
}

private extension AmbiguousNumericDateOrder {
    var shortDescription: String { self == .dayMonthYear ? "día/mes" : "mes/día" }
}
