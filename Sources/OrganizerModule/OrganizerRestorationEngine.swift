import Foundation
import Darwin
#if SWIFT_PACKAGE
import ZEUVECore
#endif

/// Shared by interrupted executions, recovery and Undo. No file-level journal writes.
struct OrganizerRestorationEngine {
    let fileManager: FileManager
    private let bases = BaseCache()

    init(fileManager: FileManager) { self.fileManager = fileManager }

    private static let ownerAttribute = "com.zeuve.organizer-owner"

    func inspect(_ item: OrganizerExecutionItem, baseFolder: URL) -> OrganizerFileState {
        do {
            if let identity = item.identity {
                guard let volume = try? identity.volumeRoot.resourceValues(forKeys: [.volumeUUIDStringKey]),
                      identity.volumeUUID == nil || volume.volumeUUIDString == identity.volumeUUID else {
                    return .volumeUnavailable
                }
            }
            try validatePath(item.source, baseFolder: baseFolder)
            try validatePath(item.destination, baseFolder: baseFolder)
            let source = try attributes(item.source)
            let destination = try attributes(item.destination)
            if source != nil && destination != nil { return .conflict }
            if let source { return matches(item, attributes: source) ? .inSource : .uncertainIdentity }
            guard let destination else { return .missing }
            guard fingerprint(destination) == item.destinationFingerprint else { return .modified }
            return matches(item, attributes: destination) ? .restorable : .uncertainIdentity
        } catch {
            return isPermission(error) ? .permissionDenied : .uncertainIdentity
        }
    }

    func restore(_ item: OrganizerExecutionItem, baseFolder: URL) -> OrganizerRestorationOutcome {
        switch inspect(item, baseFolder: baseFolder) {
        case .inSource: return .alreadyInSource
        case .conflict: return .retryableConflict
        case .modified, .uncertainIdentity: return .modified
        case .missing: return .missing
        case .volumeUnavailable: return .volumeUnavailable
        case .permissionDenied: return .permissionDenied
        case .restorable: break
        }
        do {
            // No symlink traversal when recreating original parents.
            let directory = try openParent(item.source, baseFolder: baseFolder, create: true)
            close(directory)
            // Revalidate after directory creation, immediately before the move.
            let current = inspect(item, baseFolder: baseFolder)
            guard current == .restorable else { return outcome(for: current) }
            try move(from: item.destination, to: item.source, baseFolder: baseFolder)
            return .restored
        } catch {
            if isPermission(error) { return .permissionDenied }
            let current = inspect(item, baseFolder: baseFolder)
            return current == .restorable ? .retryableConflict : outcome(for: current)
        }
    }

    func outcome(for state: OrganizerFileState) -> OrganizerRestorationOutcome {
        switch state {
        case .inSource: return .alreadyInSource
        case .restorable, .conflict: return .retryableConflict
        case .modified, .uncertainIdentity: return .modified
        case .missing: return .missing
        case .volumeUnavailable: return .volumeUnavailable
        case .permissionDenied: return .permissionDenied
        }
    }

    func captureIdentity(_ source: URL, attributes: [FileAttributeKey: Any],
                         volumes: inout [UInt64: OrganizerFileIdentity]) throws -> OrganizerFileIdentity {
        guard let inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value,
              let device = (attributes[.systemNumber] as? NSNumber)?.uint64Value else {
            throw OrganizerError.planInvalidated(source.lastPathComponent)
        }
        let volume: OrganizerFileIdentity
        if let cached = volumes[device] { volume = cached }
        else {
            let values = try source.resourceValues(forKeys: [.volumeUUIDStringKey, .volumeURLKey])
            var info = statfs()
            guard statfs(source.path, &info) == 0 else { throw posixError() }
            let type = withUnsafePointer(to: &info.f_fstypename) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) { String(cString: $0) }
            }
            volume = OrganizerFileIdentity(inode: inode, device: device, volumeUUID: values.volumeUUIDString,
                volumeRoot: values.volume ?? URL(fileURLWithPath: "/"), reliableInodes: type == "apfs" || type == "hfs")
            volumes[device] = volume
        }
        return OrganizerFileIdentity(inode: inode, device: device, volumeUUID: volume.volumeUUID,
                                     volumeRoot: volume.volumeRoot, reliableInodes: volume.reliableInodes)
    }

    func fingerprint(_ attributes: [FileAttributeKey: Any]) -> FileFingerprint? {
        guard let size = attributes[.size] as? NSNumber,
              let date = attributes[.modificationDate] as? Date else { return nil }
        return FileFingerprint(size: size.int64Value,
            modificationTimeNanoseconds: Int64((date.timeIntervalSince1970 * 1_000_000_000).rounded()))
    }

    func matches(_ item: OrganizerExecutionItem, attributes: [FileAttributeKey: Any]) -> Bool {
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              fingerprint(attributes) == item.destinationFingerprint else { return false }
        guard let identity = item.identity else { return true } // Legacy fingerprint contract.
        guard let device = (attributes[.systemNumber] as? NSNumber)?.uint64Value else { return false }
        // Device numbers can change across remounts; the stable volume UUID is checked above.
        guard identity.volumeUUID != nil || device == identity.device else { return false }
        return !identity.reliableInodes || (attributes[.systemFileNumber] as? NSNumber)?.uint64Value == identity.inode
    }

    private func attributes(_ url: URL) throws -> [FileAttributeKey: Any]? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            if errno == ENOENT || errno == ENOTDIR { return nil }
            throw posixError()
        }
        // A post-move error from an injected manager must not hide a verifiable
        // inode from rollback. Use the independent, native metadata reader.
        return try FileManager.default.attributesOfItem(atPath: url.path)
    }

    func validatePath(_ url: URL, baseFolder: URL) throws {
        let base = bases.value(for: baseFolder)
        let components = try relativeComponents(url, base: base)
        guard !base.isRedirected else { throw OrganizerError.planInvalidated(url.lastPathComponent) }
        var path = base.path
        for component in components {
            path += "/" + component
            var info = stat()
            if lstat(path, &info) == 0 {
                guard info.st_mode & S_IFMT != S_IFLNK else { throw OrganizerError.planInvalidated(url.lastPathComponent) }
            } else if errno == ENOENT || errno == ENOTDIR { return } else { throw posixError() }
        }
    }

    // The relative path is derived from text only: Foundation canonicalizes
    // /private/var differently once a leaf disappears, and resolving links here
    // would follow user-controlled ones. Each component is checked afterwards.
    private func relativeComponents(_ url: URL, base: Base) throws -> [String] {
        let path = Self.withoutPrivate(url.path)
        for prefix in base.prefixes where path.hasPrefix(prefix) {
            let components = path.dropFirst(prefix.count).split(separator: "/").map(String.init)
            guard !components.isEmpty, !components.contains(".."), !components.contains(".") else { continue }
            return components
        }
        throw OrganizerError.planInvalidated(url.lastPathComponent)
    }

    fileprivate static func withoutPrivate(_ path: String) -> String {
        for name in ["/private/var/", "/private/tmp/", "/private/etc/"] where path.hasPrefix(name) {
            return String(path.dropFirst("/private".count))
        }
        return path
    }

    fileprivate struct Base {
        let path: String
        let prefixes: [String]
        let isRedirected: Bool

        init(_ folder: URL) {
            let standard = folder.standardizedFileURL
            let resolved = standard.resolvingSymlinksInPath()
            path = standard.path
            isRedirected = resolved.path != standard.path
            prefixes = Set([folder.path, standard.path, folder.resolvingSymlinksInPath().path]).map {
                OrganizerRestorationEngine.withoutPrivate($0 + "/")
            }
        }
    }

    /// Evita recalcular la carpeta base para cada archivo de la misma operación.
    /// Cada motor pertenece a una sola operación y no se comparte entre hilos.
    private final class BaseCache {
        private var folder: URL?
        private var base: Base?

        func value(for folder: URL) -> Base {
            if let base, self.folder == folder { return base }
            let value = Base(folder)
            self.folder = folder
            base = value
            return value
        }
    }

    /// RENAME_EXCL prevents replacement atomically. Open parent descriptors keep a
    /// substituted symlink from redirecting the move outside the selected tree.
    func move(from source: URL, to destination: URL, baseFolder: URL) throws {
        if fileManager !== FileManager.default {
            // Injectable managers exercise I/O failures using the same classification.
            try fileManager.moveItem(at: source, to: destination)
            return
        }
        let from = try openParent(source, baseFolder: baseFolder, create: false)
        defer { close(from) }
        let to = try openParent(destination, baseFolder: baseFolder, create: false)
        defer { close(to) }
        if renameatx_np(from, source.lastPathComponent, to, destination.lastPathComponent, UInt32(RENAME_EXCL)) == 0 { return }
        guard errno == ENOTSUP || errno == EINVAL else { throw posixError(stage: "rename") }
        // exFAT y algunos volúmenes de red no ofrecen el movimiento exclusivo:
        // se comprueba el destino en el mismo directorio justo antes de mover.
        var info = stat()
        guard fstatat(to, destination.lastPathComponent, &info, AT_SYMLINK_NOFOLLOW) != 0 else {
            errno = EEXIST
            throw posixError(stage: "rename")
        }
        guard errno == ENOENT else { throw posixError(stage: "rename") }
        guard renameat(from, source.lastPathComponent, to, destination.lastPathComponent) == 0 else {
            throw posixError(stage: "rename")
        }
    }

    private func openParent(_ url: URL, baseFolder: URL, create: Bool) throws -> Int32 {
        let base = bases.value(for: baseFolder)
        let components = try relativeComponents(url, base: base).dropLast()
        var fd = open(base.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw posixError(stage: "open-base") }
        do {
            for name in components {
                if create && mkdirat(fd, name, 0o755) != 0 && errno != EEXIST { throw posixError() }
                let next = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard next >= 0 else { throw posixError(stage: "open-child") }
                close(fd)
                fd = next
            }
            return fd
        } catch { close(fd); throw error }
    }

    func createDirectory(_ directory: URL, baseFolder: URL, operationID: UUID, tagsOwner: Bool) throws {
        let parent = try openParent(directory, baseFolder: baseFolder, create: false)
        defer { close(parent) }
        guard mkdirat(parent, directory.lastPathComponent, 0o755) == 0 else { throw posixError(stage: "mkdir") }
        // En exFAT o red, un atributo extendido crearía un archivo «._» visible.
        guard tagsOwner else { return }
        let created = openat(parent, directory.lastPathComponent, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard created >= 0 else { throw posixError(stage: "open-created") }
        defer { close(created) }
        let bytes = Array(operationID.uuidString.utf8)
        _ = bytes.withUnsafeBytes { fsetxattr(created, Self.ownerAttribute, $0.baseAddress, bytes.count, 0, 0) }
    }

    func removeEmptyDirectories(_ directories: [URL], operationID: UUID, baseFolder: URL, legacy: Bool = false) {
        for directory in directories.sorted(by: { $0.pathComponents.count > $1.pathComponents.count }) {
            guard (try? validatePath(directory, baseFolder: baseFolder)) != nil else { continue }
            guard let parent = try? openParent(directory, baseFolder: baseFolder, create: false) else { continue }
            defer { close(parent) }
            if !legacy {
                let folder = openat(parent, directory.lastPathComponent, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard folder >= 0 else { continue }
                defer { close(folder) }
                var bytes = [UInt8](repeating: 0, count: 36)
                let count = fgetxattr(folder, Self.ownerAttribute, &bytes, bytes.count, 0, 0)
                guard count == 36, String(bytes: bytes, encoding: .utf8) == operationID.uuidString else { continue }
            }
            // unlinkat with AT_REMOVEDIR refuses anything but an empty directory;
            // the parent descriptor cannot be redirected by a substituted symlink.
            _ = unlinkat(parent, directory.lastPathComponent, AT_REMOVEDIR)
        }
    }

    private func posixError(stage: String = "inspect") -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSDebugDescriptionErrorKey: stage]) }
    private func isPermission(_ error: Error) -> Bool {
        let error = error as NSError
        return (error.domain == NSPOSIXErrorDomain && [Int(EACCES), Int(EPERM)].contains(error.code))
            || (error.domain == NSCocoaErrorDomain && [NSFileReadNoPermissionError, NSFileWriteNoPermissionError].contains(error.code))
    }
}
