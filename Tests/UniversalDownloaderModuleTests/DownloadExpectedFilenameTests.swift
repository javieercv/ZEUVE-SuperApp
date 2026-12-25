import XCTest
@testable import UniversalDownloaderModule

/// Los textos esperados proceden de ejecutar el motor real con las mismas plantillas de ZEUVE.
final class DownloadExpectedFilenameTests: XCTestCase {
    private let title = "¿Qué? 12:30 A/B: \"x\" <1> * | c\\d ñ"
    private let engineTitle = "¿Qué？ 12_30 A⧸B： ＂x＂ ＜1＞ ＊ ｜ c⧹d ñ"

    private func item(_ title: String? = nil, engine: UniversalEngineKind = .ytDLP, index: Int? = nil) -> UniversalDownloadItem {
        .init(canonicalID: "youtube:ab_1", sourceURL: URL(string: "https://example.test/v")!,
              title: title ?? self.title, playlistIndex: index, engineKind: engine)
    }

    private func settings(_ preset: DownloadFilenamePreset, numbered: Bool = false) -> UniversalDownloadSettings {
        var value = UniversalDownloadSettings()
        value.filenamePreset = preset
        value.numberPlaylistItems = numbered
        return value
    }

    func testMatchesTheEngineForEveryPreset() {
        let sut = DownloadExpectedFilename()
        let date = ISO8601DateFormatter().date(from: "2025-01-02T00:00:00Z")!
        XCTAssertEqual(sut.base(for: item(), settings: settings(.title)), engineTitle)
        XCTAssertEqual(sut.base(for: item(), settings: settings(.titleAndID)), engineTitle + " [ab_1]")
        XCTAssertEqual(sut.base(for: item(), settings: settings(.dateAndTitle), publicationDate: date), "2025-01-02 - \(engineTitle) [ab_1]")
        XCTAssertEqual(sut.base(for: item(), settings: settings(.channelAndTitle), uploader: "Canal: uno"), "Canal： uno - \(engineTitle) [ab_1]")
        XCTAssertEqual(sut.base(for: item(index: 3), settings: settings(.title, numbered: true)), "0003 - " + engineTitle)
    }

    func testLongTitleIsCutByBytesLikeTheEngine() {
        let base = DownloadExpectedFilename().base(for: item(String(repeating: "ñ", count: 300)), settings: settings(.title))
        XCTAssertEqual(base, String(repeating: "ñ", count: 90))
    }

    func testOtherEnginesUseTheTitleWithoutIdentifier() {
        let base = DownloadExpectedFilename().base(for: item("Foto: uno", engine: .galleryDL), settings: settings(.titleAndID))
        XCTAssertEqual(base, "Foto- uno")
    }

    func testEngineIsAskedToReportProgress() throws {
        let file = URL(fileURLWithPath: "/tmp/motor")
        let engines = DownloadEnginePaths(ytDLP: file, deno: file, ffmpeg: file, ffprobe: file, galleryDL: file)
        let arguments = try YTDLPDownloadCommandBuilder().arguments(
            item: item(), settings: settings(.title), engines: engines,
            downloadDirectory: file, temporaryDirectory: file, cookiesFile: nil, proxyConfiguration: nil
        )
        XCTAssertTrue(arguments.contains("--print"))
        XCTAssertTrue(arguments.contains("--progress"))
    }

    func testStatusesAreShownInSpanish() {
        XCTAssertEqual(DownloadItemResultStatus.completed.spanishName, "Completado")
        XCTAssertEqual(DownloadItemResultStatus.failed.spanishName, "Fallido")
    }
}
