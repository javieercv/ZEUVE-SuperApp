import Foundation
import XCTest
import ZEUVECore
import ZEUVEEngines
import ZEUVEStorage
@testable import UniversalDownloaderModule
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@MainActor
final class DownloaderSafetyRegressionTests: XCTestCase {
    // Aísla los espacios temporales sin depender de cómo se lancen las pruebas.
    override func setUp() async throws {
        let previous = getenv("ZEUVE_DATA_DIR").map { String(cString: $0) }
        let isolated = FileManager.default.temporaryDirectory.appendingPathComponent("zeuve-safety-data-\(UUID())")
        setenv("ZEUVE_DATA_DIR", isolated.path, 1)
        addTeardownBlock {
            if let previous { setenv("ZEUVE_DATA_DIR", previous, 1) } else { unsetenv("ZEUVE_DATA_DIR") }
            try? FileManager.default.removeItem(at: isolated)
        }
    }

    private func temporaryRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zeuve-safety-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    private func engines(at executable: URL) -> DownloadEnginePaths {
        .init(ytDLP: executable, deno: executable, ffmpeg: executable, ffprobe: executable, galleryDL: executable)
    }

    private func locator(root: URL, executable: URL? = nil, names: [String] = []) throws -> UniversalDownloaderEngineLocator {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let registry = try EngineRegistry(resourceRoot: repo.appendingPathComponent("Resources/Engines"))
        let overrides = EngineOverrideManager(root: root.appendingPathComponent("overrides"))
        if let executable {
            for name in names { try overrides.installLocalExecutable(named: name, version: "fixture", source: executable, channel: .stable) }
        }
        return .init(registry: registry, overrideManager: overrides)
    }

    private func pythonLiteral(_ value: String) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private func executable(root: URL, body: String) throws -> URL {
        let file = root.appendingPathComponent("fixture-\(UUID()).py")
        try Data(("#!/usr/bin/env python3\n" + body).utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        return file
    }

    func testProxyRequiresHostAndExplicitValidPort() throws {
        XCTAssertNil(try DownloadPathValidator.validateProxy(nil))
        XCTAssertNil(try DownloadPathValidator.validateProxy(" \n"))
        for value in ["https://proxy.example", "socks5://proxy.example"] {
            XCTAssertThrowsError(try DownloadPathValidator.validateProxy(value)) {
                XCTAssertEqual($0 as? UniversalDownloaderError, .proxyPortRequired)
                XCTAssertEqual(DownloadErrorClassifier.safeMessage(for: $0), "Indica también el puerto del proxy, por ejemplo https://proxy.ejemplo:8080.")
            }
        }
        for value in ["https://proxy.example:0", "https://proxy.example:70000", "https://:8080", "http://", "file://proxy:80"] {
            XCTAssertThrowsError(try DownloadPathValidator.validateProxy(value))
        }
        for value in ["http://proxy.example:1", "https://proxy.example:65535", "socks5://proxy.example:1080", "socks5h://proxy.example:1080", "http://[::1]:8080", "socks5://[2001:db8::1]:1080"] {
            XCTAssertEqual(try DownloadPathValidator.validateProxy(value), value)
        }
    }

    func testInvalidProxyFailsBeforeResolvingEnginesOrNetwork() async throws {
        let root = try temporaryRoot()
        let locator = try locator(root: root)
        let input = try UniversalDownloadInputValidator().validate("https://example.com/page")
        do {
            _ = try await UniversalDownloadAnalysisService(locator: locator).analyze(input, proxy: "https://proxy.example")
            XCTFail("Proxy aceptado")
        } catch { XCTAssertEqual(error as? UniversalDownloaderError, .proxyPortRequired) }
        let plan = UniversalDownloadPlan(items: [], settings: .init(), outputFolder: root, proxyHost: "https://proxy.example")
        do {
            _ = try await UniversalDownloadService(locator: locator).execute(plan: plan)
            XCTFail("Proxy aceptado")
        } catch { XCTAssertEqual(error as? UniversalDownloaderError, .proxyPortRequired) }
        let item = directItem()
        do {
            _ = try await DirectHTTPDownloadService(protocolClasses: [LimitedResponseProtocol.self]).download(item: item, to: root, proxy: "https://proxy.example")
            XCTFail("Proxy aceptado")
        } catch { XCTAssertEqual(error as? UniversalDownloaderError, .proxyPortRequired) }
    }

    func testPrivateConfigurationContentPermissionsAndFourCommands() throws {
        let root = try temporaryRoot()
        let password = "espacio ' \" \\ @ : # % ñ\nfin"
        let credentials = DownloadProxyCredentials(username: "usuario", password: password)
        let proxy = "https://proxy.example:8080"
        let input = try UniversalDownloadInputValidator().validate("https://example.com/page")
        let item = UniversalDownloadItem(canonicalID: "test", sourceURL: input.canonicalURL, title: "Prueba")
        let paths = engines(at: root.appendingPathComponent("engine"))
        for format in [DownloadProxyConfiguration.Format.ytDLP, .galleryDL] {
            let config = try XCTUnwrap(DownloadProxyConfiguration.make(proxy: proxy, credentials: credentials, format: format, parent: root.appendingPathComponent("private")))
            let directory = config.url.deletingLastPathComponent()
            for (file, mode) in [(config.url, 0o600), (directory, 0o700), (directory.deletingLastPathComponent(), 0o700)] {
                let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
                XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, mode)
            }
            let value: String
            switch format {
            case .galleryDL:
                value = try XCTUnwrap(JSONDecoder().decode([String: String].self, from: Data(contentsOf: config.url))["proxy"])
            case .ytDLP:
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                process.arguments = ["-c", "import shlex,sys; print(shlex.split(open(sys.argv[1]).read())[1],end='')", config.url.path]
                let pipe = Pipe()
                process.standardOutput = pipe
                try process.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                XCTAssertEqual(process.terminationStatus, 0)
                value = String(decoding: data, as: UTF8.self)
            }
            let components = try XCTUnwrap(URLComponents(string: value))
            XCTAssertEqual(components.user, credentials.username)
            XCTAssertEqual(components.password, password)
            let commands = try [
                YTDLPAnalysisCommandBuilder().arguments(for: input, engines: paths, proxyConfiguration: config.url),
                YTDLPDownloadCommandBuilder().arguments(item: item, settings: .init(), engines: paths, downloadDirectory: root, temporaryDirectory: root, cookiesFile: nil, proxyConfiguration: config.url),
                GalleryDLAnalysisCommandBuilder().arguments(for: input, cookiesFile: nil, proxyConfiguration: config.url),
                GalleryDLDownloadCommandBuilder().arguments(item: item, settings: .init(), downloadDirectory: root, cookiesFile: nil, proxyConfiguration: config.url)
            ]
            for arguments in commands {
                let text = arguments.joined(separator: " ")
                for secret in [proxy, "proxy.example", credentials.username, password] { XCTAssertFalse(text.contains(secret)) }
                XCTAssertFalse(arguments.contains("--proxy"))
                XCTAssertTrue(arguments.contains(config.url.path))
                for redacted in [YTDLPDownloadCommandBuilder().redacted(arguments: arguments), GalleryDLDownloadCommandBuilder().redacted(arguments: arguments)] {
                    XCTAssertFalse(redacted.contains(config.url.path))
                }
            }
            config.remove()
            XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        }
    }

    func testNoProxyAddsNoConfigurationOptions() throws {
        let root = try temporaryRoot()
        let input = try UniversalDownloadInputValidator().validate("https://example.com/page")
        let item = UniversalDownloadItem(canonicalID: "test", sourceURL: input.canonicalURL, title: "Prueba")
        let paths = engines(at: root)
        let commands = try [
            YTDLPAnalysisCommandBuilder().arguments(for: input, engines: paths),
            YTDLPDownloadCommandBuilder().arguments(item: item, settings: .init(), engines: paths, downloadDirectory: root, temporaryDirectory: root, cookiesFile: nil, proxyConfiguration: nil),
            GalleryDLAnalysisCommandBuilder().arguments(for: input, cookiesFile: nil, proxyConfiguration: nil),
            GalleryDLDownloadCommandBuilder().arguments(item: item, settings: .init(), downloadDirectory: root, cookiesFile: nil, proxyConfiguration: nil)
        ]
        for command in commands {
            XCTAssertFalse(command.contains("--config-json"))
            XCTAssertFalse(command.contains("--config-locations"))
        }
    }

    func testStalePrivateDirectoriesAreRemovedWithoutFollowingSymlinks() throws {
        let root = try temporaryRoot()
        let parent = root.appendingPathComponent("private")
        let old = try XCTUnwrap(DownloadProxyConfiguration.make(proxy: "http://proxy.example:80", credentials: nil, format: .ytDLP, parent: parent))
        let recent = try XCTUnwrap(DownloadProxyConfiguration.make(proxy: "http://proxy.example:80", credentials: nil, format: .ytDLP, parent: parent))
        let target = root.appendingPathComponent("unrelated")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let sentinel = target.appendingPathComponent("proxy.config")
        try Data("conservar".utf8).write(to: sentinel)
        try FileManager.default.createSymbolicLink(at: parent.appendingPathComponent(UUID().uuidString), withDestinationURL: target)
        let unknown = parent.appendingPathComponent("unrecognized")
        try FileManager.default.createDirectory(at: unknown, withIntermediateDirectories: true)
        let abandoned = parent.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: abandoned, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        try Data("fixture".utf8).write(to: abandoned.appendingPathComponent("proxy.config"))
        for directory in [abandoned, old.url.deletingLastPathComponent()] {
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -172_800)], ofItemAtPath: directory.path)
        }
        let next = try DownloadProxyConfiguration.make(proxy: "http://proxy.example:80", credentials: nil, format: .ytDLP, parent: parent)
        defer { recent.remove(); next?.remove() }
        XCTAssertFalse(FileManager.default.fileExists(atPath: abandoned.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: old.url.path))
        old.remove()
        XCTAssertTrue(FileManager.default.fileExists(atPath: recent.url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sentinel.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unknown.path))
    }

    func testAdaptersRemoveConfigurationOnSuccessFailureAndCancellation() async throws {
        let root = try temporaryRoot()
        let marker = root.appendingPathComponent("config-path")
        let literal = try pythonLiteral(marker.path)
        let input = try UniversalDownloadInputValidator().validate("https://example.com/page")
        for gallery in [false, true] {
            for mode in ["success", "error", "cancel"] {
                let program = try executable(root: root, body: """
                import sys,time,pathlib,shlex,json,urllib.parse,os
                opt='--config-json' if '--config-json' in sys.argv else '--config-locations'
                p=pathlib.Path(sys.argv[sys.argv.index(opt)+1])
                assert oct(p.stat().st_mode & 0o777)=='0o600'
                assert not any('proxy.example' in a or 'CANARY' in a for a in sys.argv)
                assert not any('CANARY' in v for v in os.environ.values())
                value=json.loads(p.read_text())['proxy'] if opt=='--config-json' else shlex.split(p.read_text())[1]
                assert urllib.parse.urlsplit(value).hostname=='proxy.example'
                pathlib.Path(\(literal)).write_text(str(p))
                if '\(mode)'=='cancel': time.sleep(30)
                if '\(mode)'=='error': sys.exit(12)
                """)
                let runner = ExternalProcessRunner()
                let paths = engines(at: program)
                let task = Task {
                    if gallery {
                        let result = try await GalleryDLAnalysisAdapter(runner: runner).analyze(input: input, engines: paths, cookiesFile: nil, proxy: "http://proxy.example:8080", proxyCredentials: .init(username: "CANARY", password: "CANARY"))
                        XCTAssertEqual(result.process.exitCode, mode == "error" ? 12 : 0, result.stderr)
                    } else {
                        let result = try await YTDLPAnalysisAdapter(runner: runner).analyze(input: input, engines: paths, cookiesFile: nil, browserCookies: nil, proxy: "http://proxy.example:8080", proxyCredentials: .init(username: "CANARY", password: "CANARY"), onAnalysis: { _, _ in })
                        XCTAssertEqual(result.process.exitCode, mode == "error" ? 12 : 0, result.stderr)
                    }
                }
                for _ in 0..<3_000 where !FileManager.default.fileExists(atPath: marker.path) { try await Task.sleep(for: .milliseconds(10)) }
                XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
                let configPath = try String(contentsOf: marker, encoding: .utf8)
                if mode == "cancel" { task.cancel() }
                do { try await task.value; XCTAssertNotEqual(mode, "cancel") }
                catch { XCTAssertEqual(mode, "cancel") }
                XCTAssertFalse(FileManager.default.fileExists(atPath: configPath))
                try FileManager.default.removeItem(at: marker)
            }
        }
    }

    func testUnavailableClassificationAndPriorities() {
        let classifier = DownloadErrorClassifier()
        for text in ["Video unavailable", "This video is unavailable", "HTTP Error 404: Not Found", "this video is not available", "this video isn't available", "this video isn’t available", "no longer available", "has been removed", "account has been terminated", "this content isn't available", "this content isn’t available", "video is unavailable"] {
            let result = classifier.classify(stderr: text)
            XCTAssertEqual(result.category, .unavailable, text)
            XCTAssertEqual(result.userMessage, "El contenido no está disponible: puede haberse eliminado, ser privado o haber cambiado de dirección.")
        }
        for text in ["not made this video available in your country", "not available in your country", "not available in your region", "not available in your location"] {
            XCTAssertEqual(classifier.classify(stderr: "Video unavailable: " + text).category, .geoRestricted)
        }
        for text in ["sign in", "login required", "confirm your age", "age-restricted"] {
            XCTAssertEqual(classifier.classify(stderr: "Video unavailable: " + text).category, .authenticationRequired)
        }
        XCTAssertEqual(classifier.classify(stderr: "private video").userMessage, "El contenido es privado.")
        XCTAssertEqual(classifier.classify(stderr: "requested format is not available").category, .extractionFailed)
    }

    func testDiskFullNativeNestedAndStderrPriority() {
        for text in ["No space left on device", "errno 28", "ENOSPC", "not enough space", "disk full"] {
            let result = DownloadErrorClassifier().classify(stderr: "login required video unavailable country network " + text)
            XCTAssertEqual(result.category, .diskFull)
            XCTAssertEqual(result.userMessage, DownloadDiskFullError.message)
        }
        let space = NSError(domain: NSPOSIXErrorDomain, code: 28)
        let cocoa = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)
        let wrapper = NSError(domain: "fixture", code: 1, userInfo: [NSUnderlyingErrorKey: cocoa])
        for error in [space, cocoa, wrapper, NSError(domain: NSURLErrorDomain, code: URLError.cannotWriteToFile.rawValue, userInfo: [NSUnderlyingErrorKey: wrapper]), NSError(domain: NSURLErrorDomain, code: URLError.cannotCreateFile.rawValue, userInfo: [NSUnderlyingErrorKey: space])] {
            XCTAssertTrue(DownloadErrorClassifier.isDiskFull(error))
            XCTAssertEqual(DownloadErrorClassifier.safeMessage(for: error), DownloadDiskFullError.message)
        }
        for code in [URLError.cannotWriteToFile, .cannotCreateFile] {
            XCTAssertFalse(DownloadErrorClassifier.isDiskFull(URLError(code)))
            XCTAssertFalse(DownloadErrorClassifier.isDiskFull(NSError(domain: NSURLErrorDomain, code: code.rawValue, userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: 13)])))
        }
    }

    func testLimitedReaderRejectsHeadersAndLimitsChunks() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        for path in ["nonhtml", "declared", "overflow", "valid", "status"] {
            LimitedResponseProtocol.state.reset()
            do {
                let (data, _) = try await read(path: path, session: session)
                if path == "nonhtml" { XCTAssertTrue(data.isEmpty) }
                else { XCTAssertEqual(path, "valid"); XCTAssertEqual(data, Data("<html>ok</html>".utf8)) }
            } catch {
                XCTAssertTrue(["declared", "overflow", "status"].contains(path))
                XCTAssertEqual(error as? UniversalDownloaderError, path == "status" ? .analysisFailed("Estado no válido") : .analysisFailed("Límite"))
            }
            if ["nonhtml", "declared", "status"].contains(path) {
                try await Task.sleep(for: .milliseconds(80))
                XCTAssertEqual(LimitedResponseProtocol.state.bodyCount, 0)
            }
        }
    }

    func testLimitedReaderCancellationStopsTransfer() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        LimitedResponseProtocol.state.reset()
        let task = Task { try await read(path: "stall", session: session) }
        for _ in 0..<100 where !LimitedResponseProtocol.state.started { try await Task.sleep(for: .milliseconds(10)) }
        task.cancel()
        do { _ = try await task.value; XCTFail("Cancelación ignorada") }
        catch { XCTAssertTrue(error is CancellationError) }
        for _ in 0..<100 where !LimitedResponseProtocol.state.stopped { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(LimitedResponseProtocol.state.stopped)
    }

    func testDiskFullStopsGalleryFallbackAndFragmentRetriesAndSavesHistory() async throws {
        for gallery in [false, true] {
            let root = try temporaryRoot()
            let marker = root.appendingPathComponent("attempts")
            let program = try executable(root: root, body: """
            import pathlib,sys,json
            with pathlib.Path(\(try pythonLiteral(marker.path))).open('a') as f:
                f.write(json.dumps(sys.argv[1:])+'\\n')
            print('HTTP Error 403; connection reset; no space left on device',file=sys.stderr)
            sys.exit(1)
            """)
            let locator = try locator(root: root, executable: program, names: ["yt-dlp", "gallery-dl"])
            let first = UniversalDownloadItem(canonicalID: "first", sourceURL: URL(string: "https://example.com/first")!, title: "Primero", resolvedMedia: gallery ? nil : .init(mediaURL: URL(string: "https://fixture.example/media.m3u8")!, kind: .hls), platform: gallery ? .tiktok : .webpage, mediaKind: .video, engineKind: gallery ? .galleryDL : .genericPage)
            let second = UniversalDownloadItem(canonicalID: "second", sourceURL: URL(string: "https://example.com/second")!, title: "Segundo")
            var settings = UniversalDownloadSettings(mode: .original)
            settings.network.adaptivePageFragments = true
            let history = UniversalDownloadHistoryService(repository: try HistoryRepository(database: SQLiteDatabase(url: root.appendingPathComponent("history.sqlite"))))
            let service = UniversalDownloadService(locator: locator, history: history)
            let result = try await service.execute(plan: .init(items: [first, second], settings: settings, outputFolder: root, proxyHost: "https://proxy.example:8080"))
            XCTAssertEqual(result.items.map(\.status), [.failed, .skipped])
            XCTAssertEqual(result.items[0].userMessage, DownloadDiskFullError.message)
            XCTAssertEqual(result.items[1].userMessage, DownloadDiskFullError.skippedMessage)
            XCTAssertFalse(result.wasCancelled)
            let attempts = try String(contentsOf: marker, encoding: .utf8).split(separator: "\n")
            XCTAssertEqual(attempts.count, 1)
            let arguments = try JSONDecoder().decode([String].self, from: Data(try XCTUnwrap(attempts.first).utf8))
            let option = gallery ? "--config-json" : "--config-locations"
            let index = try XCTUnwrap(arguments.firstIndex(of: option))
            XCTAssertFalse(FileManager.default.fileExists(atPath: arguments[index + 1]))
            XCTAssertEqual(try history.records().first?.id, result.id)
            try assertNoWorkspaces()
        }
    }

    func testServiceCancelInterruptsDirectTransferWithoutCancellingOuterTask() async throws {
        let root = try temporaryRoot()
        let service = UniversalDownloadService(locator: try locator(root: root), directHTTP: DirectHTTPDownloadService(protocolClasses: [LimitedResponseProtocol.self]))
        LimitedResponseProtocol.state.reset()
        let task = Task { try await service.execute(plan: .init(items: [directItem()], settings: .init(mode: .original), outputFolder: root)) }
        for _ in 0..<3_000 where !LimitedResponseProtocol.state.started { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(LimitedResponseProtocol.state.started)
        try await service.cancel()
        let result = try await task.value
        XCTAssertFalse(task.isCancelled)
        XCTAssertEqual(result.items.map(\.status), [.cancelled])
        XCTAssertTrue(result.wasCancelled)
        try assertNoWorkspaces()
    }

    func testNativeDiskFullDuringPublishingStopsRemainingItems() async throws {
        let root = try temporaryRoot()
        let marker = root.appendingPathComponent("attempts")
        let program = try executable(root: root, body: """
        import pathlib,sys
        with pathlib.Path(\(try pythonLiteral(marker.path))).open('a') as f: f.write('attempt\\n')
        directory=pathlib.Path(sys.argv[sys.argv.index('--destination')+1])
        (directory/'photo.jpg').write_bytes(bytes.fromhex('ffd8ffe000104a46494600010100000100010000ffd9'))
        """)
        let locator = try locator(root: root, executable: program, names: ["gallery-dl"])
        let fileManager = PublishingDiskFullFileManager()
        let first = UniversalDownloadItem(canonicalID: "first", sourceURL: URL(string: "https://example.com/first")!, title: "Primero", platform: .instagram, mediaKind: .photo, engineKind: .galleryDL)
        let second = UniversalDownloadItem(canonicalID: "second", sourceURL: URL(string: "https://example.com/second")!, title: "Segundo")
        let result = try await UniversalDownloadService(locator: locator, fileManager: fileManager).execute(plan: .init(items: [first, second], settings: .init(mode: .original), outputFolder: root))
        XCTAssertEqual(result.items.map(\.status), [.failed, .skipped])
        XCTAssertEqual(result.items[0].userMessage, DownloadDiskFullError.message)
        XCTAssertEqual(try String(contentsOf: marker, encoding: .utf8), "attempt\n")
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: root.path).contains { $0.hasPrefix(".zeuve-publish-") })
        try assertNoWorkspaces()
    }

    func testDiskFullWhileWritingOriginMetadataStopsRemainingItems() async throws {
        let root = try temporaryRoot()
        let marker = root.appendingPathComponent("attempts")
        let program = try executable(root: root, body: """
        import pathlib,sys
        with pathlib.Path(\(try pythonLiteral(marker.path))).open('a') as f: f.write('attempt\\n')
        if '--paths' in sys.argv:
            home=next(a[5:] for a in sys.argv if a.startswith('home:'))
            (pathlib.Path(home)/'video.mp4').write_bytes(b'synthetic media')
        else:
            print('ENOSPC',file=sys.stderr)
            sys.exit(1)
        """)
        let locator = try locator(root: root, executable: program, names: ["yt-dlp", "ffmpeg"])
        let page = URL(string: "https://example.com/page")!
        let first = UniversalDownloadItem(canonicalID: "first", sourceURL: page, title: "Primero", downloadSource: .pageDiscovered, pageOrigin: .init(pageURL: page), platform: .webpage, mediaKind: .video)
        let second = UniversalDownloadItem(canonicalID: "second", sourceURL: page, title: "Segundo")
        var settings = UniversalDownloadSettings(mode: .original)
        settings.pageSource.embedSourceMetadata = true
        let result = try await UniversalDownloadService(locator: locator).execute(plan: .init(items: [first, second], settings: settings, outputFolder: root))
        XCTAssertEqual(result.items.map(\.status), [.failed, .skipped])
        XCTAssertEqual(result.items[0].userMessage, DownloadDiskFullError.message)
        XCTAssertEqual(try String(contentsOf: marker, encoding: .utf8), "attempt\nattempt\n")
        try assertNoWorkspaces()
    }

    func testDiskFullCreatingWorkspaceCleansPartialDirectoriesAndSkipsRemainingItems() async throws {
        let root = try temporaryRoot()
        let item = UniversalDownloadItem(canonicalID: "first", sourceURL: URL(string: "https://example.com/page")!, title: "Primero")
        let second = UniversalDownloadItem(canonicalID: "second", sourceURL: item.sourceURL, title: "Segundo")
        let result = try await UniversalDownloadService(locator: locator(root: root), fileManager: WorkspaceDiskFullFileManager()).execute(plan: .init(items: [item, second], settings: .init(), outputFolder: root))
        XCTAssertEqual(result.items.map(\.status), [.failed, .skipped])
        XCTAssertEqual(result.items[0].userMessage, DownloadDiskFullError.message)
        try assertNoWorkspaces()
    }

    private func assertNoWorkspaces() throws {
        guard let dataRoot = ProcessInfo.processInfo.environment["ZEUVE_DATA_DIR"] else { return XCTFail("Las pruebas necesitan almacenamiento temporal aislado") }
        let directory = URL(fileURLWithPath: dataRoot).appendingPathComponent("Temporary/YouTube")
        if FileManager.default.fileExists(atPath: directory.path) {
            XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
        }
    }

    func testDiscoveryUsesBoundedTransportAndPreservesEmptyResultAndMessage() async throws {
        let service = UniversalPageDiscoveryService(maximumHTMLBytes: 64 * 1024, protocolClasses: [LimitedResponseProtocol.self])
        let empty = try await service.discover(pageURL: URL(string: "https://fixture.example/nonhtml")!)
        XCTAssertTrue(empty.candidates.isEmpty)
        for path in ["declared", "overflow"] {
            do {
                _ = try await service.discover(pageURL: URL(string: "https://fixture.example/\(path)")!)
                XCTFail("Límite ignorado")
            } catch {
                XCTAssertEqual(error as? UniversalDownloaderError, .analysisFailed("La página HTML supera el límite de inspección segura de 16 MB."))
            }
        }
        let valid = try await service.discover(pageURL: URL(string: "https://fixture.example/discovery")!)
        XCTAssertEqual(valid.pageTitle, "Prueba")
        XCTAssertEqual(valid.candidates.first?.url.absoluteString, "https://fixture.example/media.mp4")
    }

    func testArchiveKeepsInjectedSessionAndBoundsBothResponses() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ArchiveResponseProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let service = InstagramProfilePictureArchiveService()
        let result = try await service.searchInstagramProfile(username: "valid", session: session)
        XCTAssertEqual(result.first?.imageURL.absoluteString, "https://cdn.example/profile.jpg")
        for username in ["largeindex", "largepage"] {
            do {
                _ = try await service.searchInstagramProfile(username: username, session: session)
                XCTFail("Límite ignorado")
            } catch {
                XCTAssertEqual(error as? InstagramProfilePictureArchiveError, username == "largeindex" ? .invalidResponse : .noSnapshots)
            }
        }
        let task = Task { try await service.searchInstagramProfile(username: "stall", session: session) }
        try await Task.sleep(for: .milliseconds(50))
        task.cancel()
        do { _ = try await task.value; XCTFail("Cancelación ignorada") }
        catch { XCTAssertTrue(error is CancellationError) }
    }

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LimitedResponseProtocol.self]
        return URLSession(configuration: configuration)
    }

    private func read(path: String, session: URLSession) async throws -> (Data, URLResponse) {
        try await LimitedHTTPDataReader.read(request: URLRequest(url: URL(string: "https://fixture.example/\(path)")!), session: session, maximumBytes: 64 * 1024, limitError: UniversalDownloaderError.analysisFailed("Límite")) { response in
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UniversalDownloaderError.analysisFailed("Estado no válido") }
            return response.mimeType == "text/html"
        }
    }

    private func directItem() -> UniversalDownloadItem {
        .init(canonicalID: "direct", sourceURL: URL(string: "https://fixture.example/page")!, title: "Prueba", resolvedMedia: .init(mediaURL: URL(string: "https://fixture.example/stall")!, kind: .directFile), platform: .webpage, mediaKind: .photo, engineKind: .genericPage, expectedExtension: "jpg")
    }

    func testDirectCancellationAndRealNetworkFailureAreDistinct() async throws {
        let root = try temporaryRoot()
        LimitedResponseProtocol.state.reset()
        let task = Task { try await DirectHTTPDownloadService(protocolClasses: [LimitedResponseProtocol.self]).download(item: directItem(), to: root) }
        for _ in 0..<100 where !LimitedResponseProtocol.state.started { try await Task.sleep(for: .milliseconds(10)) }
        task.cancel()
        do { _ = try await task.value; XCTFail("Cancelación ignorada") }
        catch { XCTAssertTrue(error is CancellationError) }
        let cancelledItem = UniversalDownloadItem(canonicalID: "cancelled", sourceURL: URL(string: "https://fixture.example/page")!, title: "Prueba", resolvedMedia: .init(mediaURL: URL(string: "https://fixture.example/urlcancel")!, kind: .directFile), engineKind: .genericPage)
        do {
            _ = try await DirectHTTPDownloadService(protocolClasses: [LimitedResponseProtocol.self]).download(item: cancelledItem, to: root)
            XCTFail("Cancelación del transporte ignorada")
        } catch { XCTAssertTrue(error is CancellationError) }
        let item = UniversalDownloadItem(canonicalID: "network", sourceURL: URL(string: "https://fixture.example/page")!, title: "Prueba", resolvedMedia: .init(mediaURL: URL(string: "https://fixture.example/network")!, kind: .directFile), engineKind: .genericPage)
        do {
            _ = try await DirectHTTPDownloadService(protocolClasses: [LimitedResponseProtocol.self]).download(item: item, to: root)
            XCTFail("Fallo de red ignorado")
        } catch { XCTAssertEqual((error as? URLError)?.code, .networkConnectionLost); XCTAssertFalse(error is CancellationError) }
    }
}

private final class LimitedResponseState: @unchecked Sendable {
    private let lock = NSLock()
    private var didStart = false
    private var didStop = false
    private var bodies = 0
    func reset() { lock.lock(); defer { lock.unlock() }; didStart = false; didStop = false; bodies = 0 }
    func start() { lock.lock(); defer { lock.unlock() }; didStart = true }
    func stop() { lock.lock(); defer { lock.unlock() }; didStop = true }
    func body() { lock.lock(); defer { lock.unlock() }; bodies += 1 }
    var started: Bool { lock.lock(); defer { lock.unlock() }; return didStart }
    var stopped: Bool { lock.lock(); defer { lock.unlock() }; return didStop }
    var bodyCount: Int { lock.lock(); defer { lock.unlock() }; return bodies }
}

private final class LimitedResponseProtocol: URLProtocol, @unchecked Sendable {
    static let state = LimitedResponseState()
    private let lock = NSLock()
    private var stopped = false
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "fixture.example" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.state.start()
        guard let url = request.url else { return }
        if ["/network", "/urlcancel"].contains(url.path) { client?.urlProtocol(self, didFailWithError: URLError(url.path == "/network" ? .networkConnectionLost : .cancelled)); return }
        let headers = url.path == "/nonhtml" ? ["Content-Type": "video/mp4"] : url.path == "/declared" ? ["Content-Type": "text/html", "Content-Length": "999999"] : ["Content-Type": "text/html"]
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: url.path == "/status" ? 503 : 200, httpVersion: "HTTP/1.1", headerFields: headers)!, cacheStoragePolicy: .notAllowed)
        if url.path == "/stall" { return }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { [self] in
            lock.lock()
            defer { lock.unlock() }
            guard !stopped else { return }
            if url.path == "/overflow" {
                for _ in 0..<3 { Self.state.body(); client?.urlProtocol(self, didLoad: Data(repeating: 65, count: 32 * 1024)) }
            } else {
                Self.state.body()
                client?.urlProtocol(self, didLoad: Data((url.path == "/discovery" ? "<title>Prueba</title><video src=\"https://fixture.example/media.mp4\"></video>" : "<html>ok</html>").utf8))
            }
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() { lock.lock(); stopped = true; lock.unlock(); Self.state.stop() }
}

private final class PublishingDiskFullFileManager: FileManager, @unchecked Sendable {
    override func moveItem(at srcURL: URL, to dstURL: URL) throws {
        if dstURL.lastPathComponent.hasPrefix(".zeuve-publish-") {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)
        }
        try super.moveItem(at: srcURL, to: dstURL)
    }
    override func copyItem(at srcURL: URL, to dstURL: URL) throws {
        if dstURL.lastPathComponent.hasPrefix(".zeuve-publish-") {
            throw NSError(domain: NSPOSIXErrorDomain, code: 28)
        }
        try super.copyItem(at: srcURL, to: dstURL)
    }
}

private final class WorkspaceDiskFullFileManager: FileManager, @unchecked Sendable {
    override func createDirectory(at url: URL, withIntermediateDirectories createIntermediates: Bool, attributes: [FileAttributeKey: Any]? = nil) throws {
        if url.lastPathComponent == "metadata", UUID(uuidString: url.deletingLastPathComponent().lastPathComponent) != nil {
            throw NSError(domain: NSPOSIXErrorDomain, code: 28)
        }
        try super.createDirectory(at: url, withIntermediateDirectories: createIntermediates, attributes: attributes)
    }
}

private final class ArchiveResponseProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "web.archive.org" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        if url.absoluteString.contains("stall") { return }
        let index = url.path.contains("/cdx/")
        let excessive = index ? url.absoluteString.contains("largeindex") : url.absoluteString.contains("largepage")
        var headers = ["Content-Type": index ? "application/json" : "text/html"]
        if excessive { headers["Content-Length"] = String(16 * 1024 * 1024 + 1) }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!, cacheStoragePolicy: .notAllowed)
        if excessive { return }
        let body = index ? #"[["timestamp","original"],["20200101000000","https://www.instagram.com/valid/"]]"# : #"<meta property="og:image" content="https://cdn.example/profile.jpg">"#
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
