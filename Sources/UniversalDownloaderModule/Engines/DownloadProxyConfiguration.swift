import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Material efímero fuera del espacio que se publica como resultado.
final class DownloadProxyConfiguration: Sendable {
    enum Format: Sendable { case ytDLP, galleryDL }
    let url: URL
    private let parent: URL
    private let directoryName: String
    private let lockDescriptor: Int32
    private static let staleInterval: TimeInterval = 24 * 60 * 60

    static func proxyURL(_ proxy: String?, credentials: DownloadProxyCredentials?) throws -> String? {
        guard let proxy = try DownloadPathValidator.validateProxy(proxy) else { return nil }
        guard let credentials, !credentials.username.isEmpty else { return URLComponents(string: proxy)?.string }
        guard var components = URLComponents(string: proxy) else { throw UniversalDownloaderError.invalidProxy }
        // Codifica también saltos de línea y delimitadores antes de serializar la configuración.
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        components.percentEncodedUser = credentials.username.addingPercentEncoding(withAllowedCharacters: allowed)
        components.percentEncodedPassword = credentials.password.addingPercentEncoding(withAllowedCharacters: allowed)
        guard let value = components.string else { throw UniversalDownloaderError.invalidProxy }
        return value
    }

    /// El motor de Instagram solo admite el proxy por su entorno. Como el archivo privado,
    /// solo lo pueden leer procesos del mismo usuario; nunca aparece en los argumentos.
    static func environment(proxy: String?, credentials: DownloadProxyCredentials?) throws -> [String: String] {
        guard let value = try proxyURL(proxy, credentials: credentials) else { return [:] }
        return [
            "HTTP_PROXY": value, "http_proxy": value, "HTTPS_PROXY": value, "https_proxy": value,
            "ALL_PROXY": value, "all_proxy": value, "NO_PROXY": "", "no_proxy": "",
        ]
    }

    static func make(proxy: String?, credentials: DownloadProxyCredentials?, format: Format, parent: URL? = nil) throws -> DownloadProxyConfiguration? {
        guard let value = try proxyURL(proxy, credentials: credentials) else { return nil }
        return try DownloadProxyConfiguration(value: value, format: format, parent: parent)
    }

    private init(value: String, format: Format, parent: URL?) throws {
        self.parent = parent ?? FileManager.default.temporaryDirectory.appendingPathComponent("ZEUVE-downloader-proxy-\(getuid())", isDirectory: true)
        directoryName = UUID().uuidString
        url = self.parent.appendingPathComponent(directoryName, isDirectory: true).appendingPathComponent("proxy.config")
        let parentFD = try Self.openParent(self.parent)
        defer { close(parentFD) }
        Self.removeStale(in: self.parent, descriptor: parentFD)
        guard mkdirat(parentFD, directoryName, 0o700) == 0 else { throw Self.fileError() }
        let directoryFD = openat(parentFD, directoryName, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directoryFD >= 0 else {
            _ = unlinkat(parentFD, directoryName, AT_REMOVEDIR)
            throw Self.fileError()
        }
        do {
            guard flock(directoryFD, LOCK_EX | LOCK_NB) == 0 else { throw Self.fileError() }
            let descriptor = openat(directoryFD, "proxy.config", O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard descriptor >= 0 else { throw Self.fileError() }
            defer { close(descriptor) }
            let data: Data
            switch format {
            case .ytDLP:
                let quoted = "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
                data = Data(("--proxy " + quoted + "\n").utf8)
            case .galleryDL:
                data = try JSONEncoder().encode(["proxy": value])
            }
            try data.withUnsafeBytes { bytes in
                var offset = 0
                while offset < bytes.count {
                    let count = write(descriptor, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                    if count < 0, errno == EINTR { continue }
                    guard count > 0 else { throw Self.fileError() }
                    offset += count
                }
            }
        } catch {
            Self.removeDirectory(directoryName, parentFD: parentFD)
            close(directoryFD)
            throw error
        }
        lockDescriptor = directoryFD
    }

    func remove() {
        guard let descriptor = try? Self.openParent(parent) else { return }
        defer { close(descriptor) }
        Self.removeDirectory(directoryName, parentFD: descriptor)
    }

    deinit { remove(); close(lockDescriptor) }

    private static func openParent(_ url: URL) throws -> Int32 {
        if mkdir(url.path, 0o700) != 0, errno != EEXIST { throw fileError() }
        let descriptor = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw fileError() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o777 == 0o700 else {
            close(descriptor)
            throw UniversalDownloaderError.invalidTemporaryWorkspace
        }
        return descriptor
    }

    private static func removeStale(in parent: URL, descriptor: Int32) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: parent.path) else { return }
        for name in names where UUID(uuidString: name) != nil {
            var info = stat()
            guard fstatat(descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
                  info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid() else { continue }
            #if canImport(Darwin)
            let modified = TimeInterval(info.st_mtimespec.tv_sec)
            #else
            let modified = TimeInterval(info.st_mtim.tv_sec)
            #endif
            guard Date().timeIntervalSince1970 - modified > staleInterval else { continue }
            let childFD = openat(descriptor, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard childFD >= 0 else { continue }
            // Una operación viva conserva este bloqueo incluso si dura más de un día.
            if flock(childFD, LOCK_EX | LOCK_NB) == 0 { removeDirectory(name, parentFD: descriptor) }
            close(childFD)
        }
    }

    private static func removeDirectory(_ name: String, parentFD: Int32) {
        let descriptor = openat(parentFD, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_uid == getuid() else { return }
        // unlinkat elimina la entrada, nunca sigue un enlace simbólico.
        _ = unlinkat(descriptor, "proxy.config", 0)
        _ = unlinkat(parentFD, name, AT_REMOVEDIR)
    }

    private static func fileError() -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
}
