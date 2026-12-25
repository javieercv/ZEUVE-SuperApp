import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Proxy de las conexiones propias de ZEUVE. En HTTPS, las credenciales solo responden al reto
/// del túnel. En HTTP sin cifrar macOS no emite ese reto: van en la petición que recibe el
/// proxy y se retiran en cuanto una redirección pasa a HTTPS.
struct DownloadSessionProxy: Sendable {
    let host: String
    let port: Int
    let credentials: DownloadProxyCredentials?

    init?(_ proxy: String?, credentials: DownloadProxyCredentials?) throws {
        guard let value = try DownloadPathValidator.validateProxy(proxy) else { return nil }
        guard let components = URLComponents(string: value), let host = components.host, let port = components.port else {
            throw UniversalDownloaderError.invalidProxy
        }
        self.host = host
        self.port = port
        self.credentials = credentials.flatMap { $0.username.isEmpty ? nil : $0 }
    }

    func apply(to configuration: URLSessionConfiguration) {
        configuration.connectionProxyDictionary = [
            "HTTPEnable": 1, "HTTPProxy": host, "HTTPPort": port,
            "HTTPSEnable": 1, "HTTPSProxy": host, "HTTPSPort": port,
        ]
    }

    func authorizing(_ request: URLRequest) -> URLRequest {
        var result = request
        result.setValue(nil, forHTTPHeaderField: "Proxy-Authorization")
        guard let credentials, let url = request.url, url.scheme?.lowercased() == "http", !Self.isLoopback(url) else { return result }
        let token = Data("\(credentials.username):\(credentials.password)".utf8).base64EncodedString()
        result.setValue("Basic \(token)", forHTTPHeaderField: "Proxy-Authorization")
        return result
    }

    /// Las direcciones locales pueden no pasar por el proxy.
    private static func isLoopback(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return true }
        return host == "localhost" || host.hasSuffix(".localhost") || host.hasPrefix("127.") || host == "::1" || host == "[::1]"
    }

    static func respond(
        to challenge: URLAuthenticationChallenge, credentials: DownloadProxyCredentials?
    ) -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.isProxy() else { return (.performDefaultHandling, nil) }
        guard let credentials, challenge.previousFailureCount == 0 else { return (.rejectProtectionSpace, nil) }
        return (.useCredential, URLCredential(user: credentials.username, password: credentials.password, persistence: .none))
    }
}
