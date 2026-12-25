import Foundation
import XCTest
import ZEUVEEngines
@testable import UniversalDownloaderModule

/// Recorre análisis y descarga reales de ZEUVE con un yt-dlp simulado que se
/// comporta como YouTube sin sesión: solo funciona con los clientes
/// predeterminados. Fijar clientes o enviar cookies vuelve a dar el fallo de 0.22.0.0.
@MainActor
final class YouTubePublicVideoRegressionTests: XCTestCase {
    func testPublicVideoWithoutSessionIsAnalyzedAndDownloaded() async throws {
        #if os(macOS) && arch(arm64)
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let ffmpeg = repo.appendingPathComponent("Resources/Engines/ffmpeg/ffmpeg")
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: ffmpeg.path), "Requiere los motores preparados")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zeuve-youtube-\(UUID())")
        let output = root.appendingPathComponent("salida")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let previous = getenv("ZEUVE_DATA_DIR").map { String(cString: $0) }
        setenv("ZEUVE_DATA_DIR", root.appendingPathComponent("datos").path, 1)
        defer {
            if let previous { setenv("ZEUVE_DATA_DIR", previous, 1) } else { unsetenv("ZEUVE_DATA_DIR") }
            try? FileManager.default.removeItem(at: root)
        }

        let engine = root.appendingPathComponent("yt-dlp.py")
        try Data(#"""
        #!/usr/bin/env python3
        import json, pathlib, subprocess, sys
        a = sys.argv[1:]
        if any('player_client' in x or x in ('--extractor-args', '--cookies', '--cookies-from-browser') for x in a):
            print('ERROR: [youtube] abcdefghijk: The page needs to be reloaded.', file=sys.stderr)
            sys.exit(1)
        if a[-1] != 'https://www.youtube.com/watch?v=abcdefghijk':
            print('ERROR: unexpected URL', file=sys.stderr); sys.exit(1)
        if '--dump-json' in a:
            print(json.dumps({'id': 'abcdefghijk', 'title': 'Video de prueba', 'extractor': 'youtube',
                'extractor_key': 'Youtube', 'webpage_url': a[-1], 'duration': 1, 'availability': 'public',
                'formats': [{'format_id': '18', 'ext': 'mp4', 'vcodec': 'mpeg4', 'acodec': 'none', 'width': 64, 'height': 64}]}))
            sys.exit(0)
        home = next(x[5:] for x in a if x.startswith('home:'))
        target = pathlib.Path(home) / 'Video de prueba.mp4'
        target.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run([a[a.index('--ffmpeg-location') + 1], '-v', 'error', '-f', 'lavfi', '-i',
            'testsrc=size=64x64:rate=5:duration=1', '-c:v', 'mpeg4', str(target)], check=True)
        print('ZEUVE_FILE|' + json.dumps(str(target)))
        """#.utf8).write(to: engine)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: engine.path)
        let overrides = EngineOverrideManager(root: root.appendingPathComponent("overrides"))
        try overrides.installLocalExecutable(named: "yt-dlp", version: "fixture", source: engine, channel: .stable)
        let locator = UniversalDownloaderEngineLocator(
            registry: try EngineRegistry(resourceRoot: repo.appendingPathComponent("Resources/Engines")),
            overrideManager: overrides
        )

        let input = try UniversalDownloadInputValidator().validate("https://youtu.be/abcdefghijk", platform: .automatic)
        let analysis = try await UniversalDownloadAnalysisService(locator: locator).analyze(input)
        XCTAssertEqual(analysis.title, "Video de prueba")
        XCTAssertFalse(analysis.requiresAuthentication)

        let item = UniversalDownloadItem(
            canonicalID: "youtube:abcdefghijk",
            sourceURL: URL(string: "https://www.youtube.com/watch?v=abcdefghijk")!,
            title: analysis.title,
            platform: .youtube
        )
        let result = try await UniversalDownloadService(locator: locator)
            .execute(plan: .init(items: [item], settings: .init(mode: .original), outputFolder: output))
        XCTAssertEqual(result.items.map(\.status), [.completed], result.items.first?.userMessage ?? "")
        let files = try FileManager.default.subpathsOfDirectory(atPath: output.path).filter { $0.hasSuffix(".mp4") }
        XCTAssertEqual(files.count, 1)
        #else
        throw XCTSkip("Integración con motores incluidos requiere macOS ARM64")
        #endif
    }
}
