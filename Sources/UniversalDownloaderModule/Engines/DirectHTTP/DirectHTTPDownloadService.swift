import Foundation
import ZEUVECore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Descarga archivos multimedia ya resueltos sin recodificarlos ni cargarlos completos en memoria.
/// Se utiliza para fotografías y archivos directos descubiertos por extractores de galerías.
public struct DirectHTTPDownloadService: Sendable {
    private let fileManagerBox: SendableFileManager
    private let protocolClasses: [AnyClass]?
    private var fileManager: FileManager { fileManagerBox.fileManager }

    public init(fileManager: FileManager = .default) {
        fileManagerBox = SendableFileManager(fileManager)
        protocolClasses = nil
    }

    // Inyección de transporte para verificar URLSession sin servidores ni sesiones reales.
    init(fileManager: FileManager = .default, protocolClasses: [AnyClass]) {
        fileManagerBox = SendableFileManager(fileManager)
        self.protocolClasses = protocolClasses
    }

    public func download(
        item: UniversalDownloadItem,
        to directory: URL,
        cookiesFile: URL? = nil,
        cookieHeaderFile: URL? = nil,
        proxy: String? = nil,
        proxyCredentials: DownloadProxyCredentials? = nil,
        timeout: TimeInterval = 60
    ) async throws -> URL {
        guard let media = item.resolvedMedia,
              let mediaURL = media.mediaURL,
              media.kind == .directFile || media.kind == .unknown else {
            throw UniversalDownloaderError.noPublishedFiles
        }
        guard let scheme = mediaURL.scheme?.lowercased(), ["https", "http"].contains(scheme) else {
            throw UniversalDownloaderError.malformedURL(mediaURL.absoluteString)
        }

        let configuration = URLSessionConfiguration.ephemeral
        if let protocolClasses { configuration.protocolClasses = protocolClasses }
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = max(timeout, 600)
        configuration.urlCache = nil
        // Las credenciales se deciden expresamente para cada URL, también en redirecciones.
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let sessionProxy = try DownloadSessionProxy(proxy, credentials: proxyCredentials)
        sessionProxy?.apply(to: configuration)

        var request = URLRequest(url: mediaURL)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        request.setValue(ZEUVEProductInfo.httpUserAgentToken, forHTTPHeaderField: "User-Agent")
        let headerPolicy = DirectHTTPHeaderPolicy(
            platform: item.platform,
            resolvedURL: mediaURL,
            resolvedHeaders: media.httpHeaders,
            instagramCookieHeader: cookieHeaderFile.flatMap {
                (try? String(contentsOf: $0, encoding: .utf8)).flatMap(Self.normalizedCookieHeader)
            },
            cookies: cookiesFile.flatMap { try? NetscapeCookieFile.parse(Data(contentsOf: $0)) } ?? []
        )
        guard let initialRequest = headerPolicy.applying(to: request) else {
            throw UniversalDownloaderError.malformedURL(mediaURL.absoluteString)
        }
        let redirects = DirectHTTPRedirectDelegate(headerPolicy: headerPolicy, proxy: sessionProxy)
        let session = URLSession(configuration: configuration, delegate: redirects, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let temporaryURL: URL
        let response: URLResponse
        do {
            (temporaryURL, response) = try await session.download(for: sessionProxy?.authorizing(initialRequest) ?? initialRequest)
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled || Task.isCancelled {
                throw CancellationError()
            }
            throw error
        }
        defer { try? fileManager.removeItem(at: temporaryURL) }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(
                domain: "com.zeuve.universal-downloader.direct-media",
                code: code,
                userInfo: [NSLocalizedDescriptionKey: "El servidor no ha entregado el archivo multimedia (HTTP \(code))."]
            )
        }

        let expected = Self.extensionName(
            explicit: item.expectedExtension ?? media.extensionName,
            mimeType: response.mimeType,
            url: mediaURL
        )
        let rawBase = item.outputFilenameBase ?? item.title
        let safeBase = (try? DownloadFilenamePolicy().sanitize(rawBase)) ?? "contenido"
        let destination = directory.appendingPathComponent("\(safeBase).\(expected)", isDirectory: false)
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: temporaryURL, to: destination)
        let values = try destination.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, (values.fileSize ?? 0) > 0 else {
            try? fileManager.removeItem(at: destination)
            throw UniversalDownloaderError.noPublishedFiles
        }
        return destination
    }

    private static func normalizedCookieHeader(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let value: String
        if trimmed.lowercased().hasPrefix("cookie:") {
            value = String(trimmed.dropFirst("cookie:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            value = trimmed
        }
        guard !value.isEmpty, !value.contains("\n"), !value.contains("\r") else { return nil }
        return value
    }

    static func extensionName(explicit: String?, mimeType: String?, url: URL) -> String {
        let mime = mimeType?.lowercased() ?? ""
        let byMIME: [String: String] = [
            "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp",
            "image/gif": "gif", "image/avif": "avif", "image/heic": "heic",
            "image/tiff": "tiff", "video/mp4": "mp4", "video/webm": "webm",
            "video/quicktime": "mov", "audio/mpeg": "mp3", "audio/mp4": "m4a",
            "audio/ogg": "opus"
        ]
        // El CDN puede negociar un formato distinto al sufijo de la URL (por
        // ejemplo, WebP desde una ruta terminada en .jpg). El Content-Type de
        // la respuesta es la evidencia autoritativa del archivo recibido.
        if let value = byMIME[mime] { return value }
        let cleanedExplicit = explicit?
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            .lowercased()
        if let cleanedExplicit, cleanedExplicit.range(of: "^[a-z0-9]{1,8}$", options: .regularExpression) != nil {
            return normalizedExtension(cleanedExplicit)
        }
        let urlExtension = url.pathExtension.lowercased()
        if urlExtension.range(of: "^[a-z0-9]{1,8}$", options: .regularExpression) != nil {
            return normalizedExtension(urlExtension)
        }
        return "bin"
    }

    private static func normalizedExtension(_ value: String) -> String {
        value == "jpeg" ? "jpg" : value
    }

    fileprivate static func allowedHeader(_ name: String) -> Bool {
        let lower = name.lowercased()
        return !["host", "content-length", "connection", "proxy-authorization"].contains(lower)
    }
}

private final class SendableFileManager: @unchecked Sendable {
    let fileManager: FileManager

    init(_ fileManager: FileManager) {
        self.fileManager = fileManager
    }
}

/// yt-dlp aporta http_headers globales y por formato: el parser admite Authorization
/// y descarta Cookie. Instaloader y el descubrimiento HTML solo aportan Referer.
/// Cualquier Cookie/Authorization presente en esta API efímera pertenece únicamente
/// al origen multimedia exacto, no a la página de procedencia.
struct DirectHTTPHeaderPolicy: Sendable {
    let platform: UniversalDownloadPlatform
    let resolvedURL: URL
    let resolvedHeaders: [String: String]
    let instagramCookieHeader: String?
    let cookies: [NetscapeCookie]

    func applying(to request: URLRequest) -> URLRequest? {
        guard let url = request.url,
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme) else { return nil }
        var result = request
        result.setValue(nil, forHTTPHeaderField: "Cookie")
        result.setValue(nil, forHTTPHeaderField: "Authorization")
        result.setValue(nil, forHTTPHeaderField: "Proxy-Authorization")
        result.httpShouldHandleCookies = false
        for (name, value) in resolvedHeaders where DirectHTTPDownloadService.allowedHeader(name) {
            let sensitive = ["cookie", "authorization"].contains(name.lowercased())
            if !sensitive || Self.permitsResolvedCredentials(from: resolvedURL, to: url) {
                result.setValue(value, forHTTPHeaderField: name)
            }
        }
        if result.value(forHTTPHeaderField: "Cookie") == nil,
           Self.permitsInstagramCookie(platform: platform, url: url),
           let instagramCookieHeader {
            result.setValue(instagramCookieHeader, forHTTPHeaderField: "Cookie")
        }
        if result.value(forHTTPHeaderField: "Cookie") == nil,
           let header = NetscapeCookieFile.cookieHeader(for: url, cookies: cookies) {
            result.setValue(header, forHTTPHeaderField: "Cookie")
        }
        return result
    }

    static func permitsInstagramCookie(platform: UniversalDownloadPlatform, url: URL) -> Bool {
        guard platform == .instagram, url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil, let host = url.host?.lowercased(),
              !host.hasSuffix(".") else { return false }
        return host == "instagram.com" || host.hasSuffix(".instagram.com")
    }

    static func permitsResolvedCredentials(from origin: URL, to target: URL) -> Bool {
        guard origin.scheme?.lowercased() == "https", target.scheme?.lowercased() == "https",
              origin.user == nil, origin.password == nil, target.user == nil, target.password == nil,
              let originHost = origin.host?.lowercased(), let targetHost = target.host?.lowercased() else { return false }
        return originHost == targetHost && (origin.port ?? 443) == (target.port ?? 443)
    }
}

private final class DirectHTTPRedirectDelegate: NSObject, URLSessionTaskDelegate {
    private let headerPolicy: DirectHTTPHeaderPolicy

    private let proxy: DownloadSessionProxy?

    init(headerPolicy: DirectHTTPHeaderPolicy, proxy: DownloadSessionProxy?) {
        self.headerPolicy = headerPolicy
        self.proxy = proxy
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let (disposition, credential) = DownloadSessionProxy.respond(to: challenge, credentials: proxy?.credentials)
        completionHandler(disposition, credential)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        let allowed = headerPolicy.applying(to: request)
        completionHandler(allowed.map { proxy?.authorizing($0) ?? $0 })
    }
}
