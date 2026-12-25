import XCTest
import Network
import ZEUVECore
@testable import UniversalDownloaderModule

/// Proxy HTTP local: exige credenciales y nunca reenvía nada a internet.
private final class LocalProxy: @unchecked Sendable {
    struct Request: Equatable { let line: String; let authorization: String? }
    private let listener: NWListener
    private let lock = NSLock()
    private var recorded: [Request] = []
    private let body: String
    var requests: [Request] { lock.lock(); defer { lock.unlock() }; return recorded }
    var address: String { "http://127.0.0.1:\(listener.port!.rawValue)" }

    init(body: String) throws {
        self.body = body
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [weak self] in $0.start(queue: .global()); self?.receive($0, Data()) }
        listener.start(queue: .global())
        guard ready.wait(timeout: .now() + 5) == .success else { throw CocoaError(.featureUnsupported) }
    }
    func stop() { listener.cancel() }

    private func receive(_ connection: NWConnection, _ previous: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, done, _ in
            guard let self else { return }
            let buffer = previous + (data ?? Data())
            guard let text = String(data: buffer, encoding: .utf8), text.contains("\r\n\r\n") else {
                if !done { receive(connection, buffer) }
                return
            }
            let lines = text.components(separatedBy: "\r\n")
            let authorization = lines.first { $0.lowercased().hasPrefix("proxy-authorization:") }.map { String($0.dropFirst(20)).trimmingCharacters(in: .whitespaces) }
            lock.lock(); recorded.append(.init(line: lines[0], authorization: authorization)); lock.unlock()
            let response: String
            if authorization == nil {
                response = "HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm=\"qa\"\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            } else if lines[0].hasPrefix("CONNECT") {
                response = "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            } else {
                response = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            }
            connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}

final class DownloadProxyConnectionTests: XCTestCase {
    private let credentials = DownloadProxyCredentials(username: "usuario", password: "clave ficticia")
    private var expected: String { "Basic " + Data("usuario:clave ficticia".utf8).base64EncodedString() }

    func testDirectDownloadAuthenticatesWithTheProxy() async throws {
        let proxy = try LocalProxy(body: "contenido"); defer { proxy.stop() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func item(_ url: String) -> UniversalDownloadItem {
            .init(canonicalID: "d", sourceURL: URL(string: url)!, title: "Prueba",
                  resolvedMedia: .init(mediaURL: URL(string: url)!, kind: .directFile), platform: .webpage, mediaKind: .photo,
                  engineKind: .genericPage, expectedExtension: "jpg")
        }
        let file = try await DirectHTTPDownloadService().download(
            item: item("http://fixture.example/a.jpg"), to: root, proxy: proxy.address, proxyCredentials: credentials, timeout: 10)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "contenido")
        XCTAssertEqual(proxy.requests.last, .init(line: "GET http://fixture.example/a.jpg HTTP/1.1", authorization: expected))

        // HTTPS: las credenciales van en el túnel hacia el proxy, no en la petición al servidor.
        do {
            _ = try await DirectHTTPDownloadService().download(
                item: item("https://fixture.example/b.jpg"), to: root, proxy: proxy.address, proxyCredentials: credentials, timeout: 10)
            XCTFail("El proxy de prueba no abre túneles")
        } catch {}
        let tunnel = try XCTUnwrap(proxy.requests.last)
        XCTAssertTrue(tunnel.line.hasPrefix("CONNECT fixture.example:443"))
        XCTAssertEqual(tunnel.authorization, expected)
    }

    func testWrongOrMissingCredentialsDoNotLoop() async throws {
        let proxy = try LocalProxy(body: ""); defer { proxy.stop() }
        do {
            _ = try await UniversalPageDiscoveryService().discover(pageURL: URL(string: "http://fixture.example/")!, proxy: proxy.address, timeoutSeconds: 5)
            XCTFail("Se aceptó una respuesta 407")
        } catch {}
        XCTAssertLessThanOrEqual(proxy.requests.count, 2)
    }

    func testPageDiscoveryAuthenticatesWithTheProxy() async throws {
        let proxy = try LocalProxy(body: "<html><title>Prueba</title></html>"); defer { proxy.stop() }
        let page = try await UniversalPageDiscoveryService().discover(
            pageURL: URL(string: "http://fixture.example/")!, proxy: proxy.address, proxyCredentials: credentials, timeoutSeconds: 10)
        XCTAssertEqual(page.pageTitle, "Prueba")
        XCTAssertEqual(proxy.requests.last?.authorization, expected)
    }

    func testArchiveSearchUsesTheProxy() async throws {
        let proxy = try LocalProxy(body: ""); defer { proxy.stop() }
        do {
            _ = try await InstagramProfilePictureArchiveService().searchInstagramProfile(
                username: "prueba", proxy: proxy.address, proxyCredentials: credentials)
            XCTFail("El proxy de prueba no abre túneles")
        } catch {}
        XCTAssertTrue(proxy.requests.contains { $0.line.hasPrefix("CONNECT web.archive.org:443") && $0.authorization == expected })
    }

    func testCredentialsNeverTravelToHTTPSOrLoopbackServers() throws {
        let proxy = try XCTUnwrap(DownloadSessionProxy("http://proxy.example:8080", credentials: credentials))
        func header(_ url: String) -> String? {
            var request = URLRequest(url: URL(string: url)!)
            request.setValue("heredada", forHTTPHeaderField: "Proxy-Authorization")
            return proxy.authorizing(request).value(forHTTPHeaderField: "Proxy-Authorization")
        }
        XCTAssertEqual(header("http://fixture.example/"), expected)
        for url in ["https://fixture.example/", "http://127.0.0.1:80/", "http://localhost/", "http://[::1]/"] { XCTAssertNil(header(url), url) }
    }

    func testInstagramEngineReceivesTheProxyOnlyThroughItsEnvironment() throws {
        XCTAssertTrue(try DownloadProxyConfiguration.environment(proxy: nil, credentials: credentials).isEmpty)
        let values = try DownloadProxyConfiguration.environment(proxy: "http://proxy.example:8080", credentials: credentials)
        for key in ["HTTP_PROXY", "HTTPS_PROXY", "https_proxy", "ALL_PROXY"] {
            XCTAssertEqual(values[key], "http://usuario:clave%20ficticia@proxy.example:8080")
        }
        // Una exclusión heredada no puede saltarse el proxy elegido.
        XCTAssertEqual([values["NO_PROXY"], values["no_proxy"]], ["", ""])
    }

    func testProfileAndPublicPostRunTheEngineBehindTheProxy() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let engine = root.appendingPathComponent("motor.py")
        try Data("#!/usr/bin/env python3\nimport os,sys\nsys.stderr.write(os.environ.get('HTTPS_PROXY','sin proxy')+'|'+' '.join(sys.argv[1:]))\n".utf8).write(to: engine)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: engine.path)
        let engines = DownloadEnginePaths(ytDLP: engine, deno: engine, ffmpeg: engine, ffprobe: engine, galleryDL: engine, instagramCatalog: engine)
        let adapter = InstagramAnalysisAdapter(runner: .init())
        let profile = try UniversalDownloadInputValidator().validate("https://www.instagram.com/prueba/")
        let post = try UniversalDownloadInputValidator().validate("https://www.instagram.com/p/ABCDEFG/")
        let outputs = [
            try await adapter.analyzeProfile(input: profile, engines: engines, cookiesFile: nil, cookieHeaderFile: nil,
                proxy: "http://proxy.example:8080", proxyCredentials: credentials, limit: 1, cursor: nil).stderr,
            try await adapter.analyzeDirect(input: post, engines: engines, cookiesFile: nil, cookieHeaderFile: nil,
                proxy: "http://proxy.example:8080", proxyCredentials: credentials).stderr,
        ]
        for output in outputs {
            let parts = output.split(separator: "|", maxSplits: 1).map(String.init)
            XCTAssertEqual(parts.first, "http://usuario:clave%20ficticia@proxy.example:8080")
            XCTAssertFalse(try XCTUnwrap(parts.last).contains("ficticia"), "Las credenciales no pueden ir en los argumentos")
        }
    }
}
