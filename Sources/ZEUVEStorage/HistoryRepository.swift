import Foundation
#if SWIFT_PACKAGE
import ZEUVECore
#endif

public final class HistoryRepository: @unchecked Sendable {
    private let database: SQLiteDatabase

    public convenience init(database: SQLiteDatabase) throws {
        try self.init(database: database, migrate: true)
    }

    init(database: SQLiteDatabase, migrate: Bool) throws {
        self.database = database
        if migrate { try StorageMigrations.migrate(database) }
    }

    public func add(_ record: OperationHistoryRecord) throws {
        try database.execute(
            """
            INSERT INTO operation_history(
                id, module_id, kind, base_folder, created_at, status, undo_available, payload, summary
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            bindings: [
                .text(record.id.uuidString),
                .text(record.moduleID),
                .text(record.kind),
                record.baseFolder.map(SQLiteValue.text) ?? .null,
                .text(Self.encodeDate(record.createdAt)),
                .text(record.status.rawValue),
                .integer(record.undoAvailable ? 1 : 0),
                .blob(record.payload),
                try record.summary.map { .blob(try JSONEncoder().encode($0)) } ?? .null,
            ]
        )
    }

    public func updateUndoState(
        id: UUID,
        status: OperationStatus,
        undoAvailable: Bool,
        payload: Data? = nil,
        summary: OperationHistorySummary? = nil
    ) throws {
        if let payload {
            try database.execute(
                "UPDATE operation_history SET status = ?, undo_available = ?, payload = ?, summary = ? WHERE id = ?",
                bindings: [.text(status.rawValue), .integer(undoAvailable ? 1 : 0), .blob(payload), try summary.map { .blob(try JSONEncoder().encode($0)) } ?? .null, .text(id.uuidString)]
            )
        } else {
            try database.execute(
                "UPDATE operation_history SET status = ?, undo_available = ?, summary = NULL WHERE id = ?",
                bindings: [.text(status.rawValue), .integer(undoAvailable ? 1 : 0), .text(id.uuidString)]
            )
        }
    }

    public func record(id: UUID) throws -> OperationHistoryRecord? {
        let rows = try database.query("SELECT * FROM operation_history WHERE id = ?", bindings: [.text(id.uuidString)])
        return try rows.first.map(decode)
    }

    public func records(moduleID: String? = nil, limit: Int = 100) throws -> [OperationHistoryRecord] {
        let safeLimit = max(1, min(limit, 1_000))
        let rows: [[String: SQLiteValue]]
        if let moduleID {
            rows = try database.query(
                "SELECT * FROM operation_history WHERE module_id = ? ORDER BY created_at DESC LIMIT ?",
                bindings: [.text(moduleID), .integer(Int64(safeLimit))]
            )
        } else {
            rows = try database.query(
                "SELECT * FROM operation_history ORDER BY created_at DESC LIMIT ?",
                bindings: [.integer(Int64(safeLimit))]
            )
        }
        return try rows.map(decode)
    }

    public func latestUndoable(moduleID: String, baseFolder: String) throws -> OperationHistoryRecord? {
        let rows = try database.query(
            """
            SELECT * FROM operation_history
            WHERE module_id = ? AND base_folder = ? AND undo_available = 1
            ORDER BY created_at DESC LIMIT 1
            """,
            bindings: [.text(moduleID), .text(baseFolder)]
        )
        return try rows.first.map(decode)
    }

    public func journalRepository() throws -> OrganizerJournalRepository {
        try OrganizerJournalRepository(database: database)
    }

    /// No payload column is selected. Legacy summaries are built one record at a time.
    public func summaries(
        moduleID: String? = nil, limit: Int = 100,
        makeSummary: (OperationHistoryRecord) throws -> OperationHistorySummary
    ) throws -> [OperationHistoryRecord] {
        let columns = "id, module_id, kind, base_folder, created_at, status, undo_available, summary, X'' AS payload"
        let filter = moduleID == nil ? "" : " WHERE module_id = ?"
        var bindings: [SQLiteValue] = moduleID.map { [.text($0)] } ?? []
        bindings.append(.integer(Int64(max(1, min(limit, 1_000)))))
        let rows = try database.query(
            "SELECT \(columns) FROM operation_history\(filter) ORDER BY created_at DESC, id LIMIT ?", bindings: bindings
        )
        return try rows.map { row in
            var record = try decode(row)
            if record.summary?.revision != OperationHistorySummary.currentRevision {
                // Release each large payload before fetching the next. Re-read inside the
                // transaction so a concurrent undo cannot install a stale summary.
                record = try database.transaction {
                    guard let full = try self.record(id: record.id) else { return record }
                    let summary: OperationHistorySummary
                    if let saved = full.summary, saved.revision == OperationHistorySummary.currentRevision { summary = saved }
                    else { summary = try makeSummary(full) }
                    try database.execute("UPDATE operation_history SET summary = ? WHERE id = ?",
                                         bindings: [.blob(try JSONEncoder().encode(summary)), .text(full.id.uuidString)])
                    return OperationHistoryRecord(id: full.id, moduleID: full.moduleID, kind: full.kind,
                        baseFolder: full.baseFolder, createdAt: full.createdAt, status: full.status,
                        undoAvailable: full.undoAvailable, payload: Data(), summary: summary)
                }
            }
            return record
        }
    }

    /// Pending journals are independent and are never deleted by history cleanup.
    public func delete(id: UUID) throws {
        let lease = try journalRepository().acquire(id: id)
        defer { withExtendedLifetime(lease) {} }
        try database.transaction {
            let pending = try database.query("SELECT id FROM organizer_journal WHERE id = ?", bindings: [.text(id.uuidString)])
            guard pending.isEmpty else { throw OrganizerJournalError.busy }
            try database.execute("DELETE FROM cleaner_undo_items WHERE operation_id = ?", bindings: [.text(id.uuidString)])
            try database.execute("DELETE FROM operation_history WHERE id = ?", bindings: [.text(id.uuidString)])
        }
    }

    public func deleteResolved() throws {
        let journal = try journalRepository()
        let predicate = "undo_available = 0 AND status NOT IN ('queued', 'running', 'cancelling') AND id NOT IN (SELECT id FROM organizer_journal)"
        let rows = try database.query("SELECT id FROM operation_history WHERE \(predicate) ORDER BY id")
        for row in rows {
            guard let id = UUID(uuidString: try row.string("id")) else { throw SQLiteDatabaseError.invalidColumn("id") }
            do {
                let lease = try journal.acquire(id: id)
                defer { withExtendedLifetime(lease) {} }
                try database.transaction {
                    // Revalidate after acquiring the operation lock.
                    let resolved = try database.query("SELECT id FROM operation_history WHERE id = ? AND \(predicate)",
                                                      bindings: [.text(id.uuidString)])
                    guard !resolved.isEmpty else { return }
                    try database.execute("DELETE FROM cleaner_undo_items WHERE operation_id = ?", bindings: [.text(id.uuidString)])
                    try database.execute("DELETE FROM operation_history WHERE id = ?", bindings: [.text(id.uuidString)])
                }
            } catch OrganizerJournalError.busy { continue }
        }
    }

    private func decodeSummary(_ row: [String: SQLiteValue]) throws -> OperationHistorySummary? {
        guard case .blob(let data) = row["summary"] else { return nil }
        return try JSONDecoder().decode(OperationHistorySummary.self, from: data)
    }

    private static func encodeDate(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func decodeDate(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value)
    }

    private func decode(_ row: [String: SQLiteValue]) throws -> OperationHistoryRecord {
        guard let id = UUID(uuidString: try row.string("id")) else {
            throw SQLiteDatabaseError.invalidColumn("id")
        }
        guard let date = Self.decodeDate(try row.string("created_at")) else {
            throw SQLiteDatabaseError.invalidColumn("created_at")
        }
        guard let status = OperationStatus(rawValue: try row.string("status")) else {
            throw SQLiteDatabaseError.invalidColumn("status")
        }
        return OperationHistoryRecord(
            id: id,
            moduleID: try row.string("module_id"),
            kind: try row.string("kind"),
            baseFolder: try row.optionalString("base_folder"),
            createdAt: date,
            status: status,
            undoAvailable: try row.integer("undo_available") != 0,
            payload: try row.blob("payload"),
            summary: try decodeSummary(row)
        )
    }
}
