import Foundation

/// Recuentos en español con singular y plural correctos: «1 archivo», «2 archivos».
public enum SpanishCount {
    public static func text(_ count: Int, _ one: String, _ many: String) -> String {
        "\(count.formatted(.number.locale(Locale(identifier: "es_ES")))) \(count == 1 ? one : many)"
    }

    public static func files(_ count: Int) -> String { text(count, "archivo", "archivos") }
    public static func elements(_ count: Int) -> String { text(count, "elemento", "elementos") }
    public static func operations(_ count: Int) -> String { text(count, "operación", "operaciones") }
    public static func correct(_ count: Int) -> String { text(count, "correcto", "correctos") }
    public static func failed(_ count: Int) -> String { text(count, "fallido", "fallidos") }
    public static func skipped(_ count: Int) -> String { text(count, "omitido", "omitidos") }
    public static func cancelled(_ count: Int) -> String { text(count, "cancelado", "cancelados") }
}
