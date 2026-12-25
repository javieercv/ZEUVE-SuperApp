import Foundation
import Darwin
#if SWIFT_PACKAGE
import ZEUVECore
#endif

public enum OrganizerJournalError: LocalizedError, Equatable {
    case busy
    case lockUnavailable
    case planNotSaved

    public var errorDescription: String? {
        switch self {
        case .busy: return "Esta organización sigue activa o ya se está recuperando."
        case .lockUnavailable: return "No se ha podido bloquear la organización de forma segura. No se ha movido ningún archivo."
        case .planNotSaved: return "No se ha podido guardar el diario de recuperación. No se ha movido ningún archivo."
        }
    }
}

/// The kernel releases this lock even after SIGKILL. The owner removes the file
/// before releasing it; `acquire` rejects a descriptor whose path has changed.
public final class OrganizerJournalLease: Sendable {
    private let descriptor: Int32
    private let path: String
    fileprivate init(descriptor: Int32, path: String) {
        self.descriptor = descriptor
        self.path = path
    }
    deinit {
        unlink(path)
        close(descriptor)
    }
}

public struct OrganizerJournalRecord: Sendable, Identifiable {
    public let id: UUID
    public let baseFolder: URL
    public let createdAt: Date
    public let payload: Data
}

public final class OrganizerJournalRepository: Sendable {
    private let database: SQLiteDatabase
    private let lockDirectory: URL

    public init(database: SQLiteDatabase) throws {
        self.database = database
        lockDirectory = database.url.resolvingSymlinksInPath().appendingPathExtension("organizer-locks")
        try StorageMigrations.migrate(database)
    }

    public func acquire(id: UUID) throws -> OrganizerJournalLease {
        do {
            try FileManager.default.createDirectory(at: lockDirectory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch { throw OrganizerJournalError.lockUnavailable }
        let path = lockDirectory.appendingPathComponent(id.uuidString).path
        for _ in 0..<100 {
            let fd = open(path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
            guard fd >= 0 else { throw OrganizerJournalError.lockUnavailable }
            guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
                let code = errno
                close(fd)
                throw code == EWOULDBLOCK ? OrganizerJournalError.busy : OrganizerJournalError.lockUnavailable
            }
            // El propietario anterior pudo retirar el archivo entre open y flock.
            var held = stat(), current = stat()
            if fstat(fd, &held) == 0, lstat(path, &current) == 0,
               held.st_ino == current.st_ino, held.st_dev == current.st_dev {
                return OrganizerJournalLease(descriptor: fd, path: path)
            }
            close(fd)
        }
        throw OrganizerJournalError.busy
    }

    public func savePlan(id: UUID, baseFolder: URL, createdAt: Date, payload: Data) throws {
        do {
            try database.durableTransaction {
                let existing = try database.query("SELECT id FROM operation_history WHERE id = ?", bindings: [.text(id.uuidString)])
                guard existing.isEmpty else { throw OrganizerJournalError.planNotSaved }
                try database.execute("""
                    INSERT INTO organizer_journal(id, base_folder, created_at, payload) VALUES(?, ?, ?, ?)
                    """, bindings: [.text(id.uuidString), .text(baseFolder.path),
                                    .text(String(createdAt.timeIntervalSince1970)), .blob(payload)])
            }
        } catch { throw OrganizerJournalError.planNotSaved }
    }

    public func ids() throws -> [UUID] {
        try database.query("SELECT id FROM organizer_journal ORDER BY created_at, id").map {
            guard let id = UUID(uuidString: try $0.string("id")) else {
                throw SQLiteDatabaseError.invalidColumn("id")
            }
            return id
        }
    }

    public func record(id: UUID) throws -> OrganizerJournalRecord? {
        try database.query("SELECT * FROM organizer_journal WHERE id = ?", bindings: [.text(id.uuidString)]).first.map {
            guard let date = Double(try $0.string("created_at")) else {
                throw SQLiteDatabaseError.invalidColumn("created_at")
            }
            return OrganizerJournalRecord(id: id, baseFolder: URL(fileURLWithPath: try $0.string("base_folder")),
                                          createdAt: Date(timeIntervalSince1970: date), payload: try $0.blob("payload"))
        }
    }

    public func remove(id: UUID) throws {
        try database.execute("DELETE FROM organizer_journal WHERE id = ?", bindings: [.text(id.uuidString)])
    }

    /// The history insert and journal deletion must use this exact connection.
    public func finish(record: OperationHistoryRecord) throws {
        try database.transaction {
            let history = try HistoryRepository(database: database, migrate: false)
            try history.add(record)
            try remove(id: record.id)
        }
    }
}
