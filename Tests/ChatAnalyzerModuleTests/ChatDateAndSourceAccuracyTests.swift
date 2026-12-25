import XCTest
@testable import ChatAnalyzerModule
import ZEUVECore
import ZEUVEStorage
import ZEUVEOperations

final class ChatDateAndSourceAccuracyTests: XCTestCase {
    private var root: URL!
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("chat-accuracy-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    private func write(_ text: String, _ name: String = "chat.txt") throws -> URL {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }
    private func zip(_ file: URL, _ name: String) throws -> URL {
        let destination = root.appendingPathComponent(name)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-q", "-j", destination.path, file.path]
        try process.run(); process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return destination
    }
    private func read(_ text: String, order: AmbiguousNumericDateOrder = .dayMonthYear) throws -> WhatsAppImportResult {
        var settings = ChatAnalyzerSettings(); settings.numericDateOrder = order
        return try WhatsAppImporter(settings: settings).importText(at: write(text))
    }
    private func days(_ result: WhatsAppImportResult) -> [String] {
        result.messages.sorted { $0.sourcePosition < $1.sourcePosition }.map {
            let parts = ChatAnalytics.calendar.dateComponents([.year, .month, .day], from: $0.timestamp)
            return "\(parts.year!)-\(parts.month!)-\(parts.day!)"
        }
    }

    // MARK: Fechas

    func testFileOrderWinsOverTheSetting() throws {
        let american = "[1/2/25, 10:00] Ana: a\n[1/25/25, 10:00] Luis: b\n[2/3/25, 10:00] Ana: c\n"
        let result = try read(american)
        XCTAssertEqual(days(result), ["2025-1-2", "2025-1-25", "2025-2-3"])
        XCTAssertFalse(result.messages.contains(where: \.hasUncertainDate))
        XCTAssertEqual(result.summary.warnings.map(\.code), ["date-order-from-file"])

        let european = try read("[1/2/25, 10:00] Ana: a\n[25/2/25, 10:00] Luis: b\n", order: .monthDayYear)
        XCTAssertEqual(days(european), ["2025-2-1", "2025-2-25"])
        XCTAssertEqual(european.summary.warnings.map(\.code), ["date-order-from-file"])
    }

    func testMatchingOrderNeedsNoWarningAndAmbiguousFileUsesTheSetting() throws {
        XCTAssertEqual(try read("[1/2/25, 10:00] Ana: a\n[25/2/25, 10:00] Luis: b\n").summary.warnings.map(\.code), [])
        let text = "[1/2/25, 10:00] Ana: a\n[3/2/25, 10:00] Luis: b\n"
        let first = try read(text), second = try read(text, order: .monthDayYear)
        XCTAssertEqual(days(first), ["2025-2-1", "2025-2-3"])
        XCTAssertEqual(days(second), ["2025-1-2", "2025-3-2"])
        for result in [first, second] {
            XCTAssertTrue(result.messages.allSatisfy(\.hasUncertainDate))
            XCTAssertEqual(result.summary.warnings.map(\.code), ["ambiguous-dates"])
        }
    }

    func testMixedOrderKeepsClearDatesAndWarns() throws {
        let result = try read("[13/1/25, 10:00] Ana: a\n[14/1/25, 10:00] Ana: b\n[1/25/25, 10:00] Luis: c\n[1/2/25, 10:00] Ana: d\n")
        XCTAssertEqual(days(result), ["2025-1-13", "2025-1-14", "2025-1-25", "2025-2-1"])
        XCTAssertEqual(result.summary.warnings.map(\.code), ["mixed-date-order"])
    }

    /// La prueba se detiene pronto si el orden es claro, pero una fecha posterior contraria no puede desbordarse.
    func testDateAfterEarlyStopNeverOverflowsAndImpossibleDatesAreNotHeaders() throws {
        let clear = (13...28).map { "[\($0)/1/25, 10:00] Ana: \($0)" }
        let result = try read((clear + ["[2/25/25, 10:00] Luis: tarde", "[31/2/25, 10:00] Ana: imposible", "[40/40/25, 10:00] Ana: imposible"]).joined(separator: "\n"))
        XCTAssertEqual(result.messages.count, clear.count + 1)
        XCTAssertEqual(days(result).last, "2025-2-25")
        XCTAssertTrue(try XCTUnwrap(result.messages.first { $0.author == "Luis" }).text.hasSuffix("[40/40/25, 10:00] Ana: imposible"))
    }

    func testArchiveUsesTheSameOrderAndInstagramNumericDatesFollowThePage() throws {
        let file = try write("[1/2/25, 10:00] Ana: a\n[1/25/25, 10:00] Luis: b\n")
        XCTAssertEqual(days(try WhatsAppImporter(settings: .init()).importArchive(at: zip(file, "chat.zip"))), ["2025-1-2", "2025-1-25"])

        let html = "<html><body>" + [("01/02/2025 10:00", "uno"), ("01/25/2025 10:00", "dos")].map {
            "<div class=\"_a6-g\"><h2 class=\"_a6-h\">Ana</h2><div class=\"_a6-p\">\($0.1)</div><div class=\"_a6-o\">\($0.0)</div></div>"
        }.joined() + "</body></html>"
        var settings = ChatAnalyzerSettings(); settings.instagramTimeZone = .alreadySpain
        let page = try InstagramImporter(settings: settings).importHTMLFiles([write(html, "message_1.html")])
        XCTAssertEqual(page.messages.map { ChatAnalytics.calendar.component(.month, from: $0.timestamp) }, [1, 1])
        XCTAssertFalse(page.messages.contains(where: \.hasUncertainDate))
        XCTAssertEqual(page.summary.warnings.map(\.code), ["date-order-from-file"])
    }

    // MARK: Avisos del sistema

    func testSystemNoticesAreNotParticipants() throws {
        let mark = "\u{200E}"
        let result = try read("""
        25/2/25, 10:00 - Los mensajes y las llamadas están cifrados de extremo a extremo. Más información: ajustes
        25/2/25, 10:01 - Ana cambió el asunto a "Cena: viernes"
        25/2/25, 10:02 - Luis created group "Plan: B"
        [25/2/25, 10:03:00] Cena: \(mark)Ana añadió a Luis
        [25/2/25, 10:04:00] Luis: \(mark)Luis cambió el icono de este grupo
        """)
        XCTAssertTrue(result.messages.allSatisfy(\.isSystem))
        XCTAssertEqual(result.messages.map(\.text)[1], "Ana cambió el asunto a \"Cena: viernes\"")
        XCTAssertEqual(result.messages.last?.text, "Luis cambió el icono de este grupo")
    }

    func testRealMessagesThatLookLikeNoticesKeepTheirAuthor() throws {
        let mark = "\u{200E}"
        let result = try read("""
        [25/2/25, 10:00:00] Ana: Luis creó el grupo ayer: qué risa
        [25/2/25, 10:01:00] Luis: \(mark)<adjunto: foto.jpg>
        \(mark)[25/2/25, 10:02:00] Ana: \(mark)imagen omitida
        [25/2/25, 10:03:00] Luis: \(mark)Llamada perdida
        [25/2/25, 10:04:00] Ana: \(mark)Este mensaje fue eliminado
        25/2/25, 10:05 - Luis - trabajo: ella salió del grupo
        """)
        XCTAssertEqual(result.messages.map(\.author), ["Ana", "Luis", "Ana", "Luis", "Ana", "Luis - trabajo"])
        XCTAssertFalse(result.messages.contains(where: \.isSystem))
    }

    // MARK: Fuentes repetidas

    private func analyze(_ urls: [URL], selections: [URL: String] = [:]) async throws -> (messages: Int, codes: [String], missing: Int) {
        let inputs = try urls.map { url in
            let kind: ChatInputKind = url.pathExtension == "zip" ? .zip : (url.pathExtension == "html" ? .instagramHTML : .whatsappText)
            return ChatInput(url: url, kind: kind, estimatedPlatform: kind == .instagramHTML ? .instagram : .whatsapp, fingerprint: try .read(url))
        }
        let service = ChatAnalyzerService(coordinator: OperationCoordinator(), history: .init(repository: nil), logger: nil,
                                          workspaceBaseDirectory: root.appendingPathComponent("w"))
        let session = try await service.analyze(.init(inputs: inputs, whatsappTextSelections: selections, settings: .init()))
        defer { session.close() }
        return (session.result.messageCount, session.result.summary.warnings.map(\.code), session.result.summary.missingAttachments)
    }

    func testIdenticalConversationUnderAnotherNameIsCountedOnceAndKeepsTheArchive() async throws {
        let text = "[25/2/25, 10:00] Ana: hola\n[25/2/25, 10:01] Luis: <adjunto: falta.jpg>\n"
        let first = try write(text, "uno.txt"), second = try write(text, "dos.txt")
        let archive = try zip(first, "chat.zip")
        let result = try await analyze([second, first, archive])
        XCTAssertEqual(result.messages, 2)
        XCTAssertEqual(result.codes.filter { $0 == "identical-source" }.count, 2)
        XCTAssertEqual(result.missing, 1, "Debe conservarse el ZIP, que sí permite comprobar adjuntos")
    }

    func testSimilarConversationsAreBothKept() async throws {
        let first = try write("[25/2/25, 10:00] Ana: hola\n", "uno.txt")
        let second = try write("[25/2/25, 10:00] Ana: hola\n[25/2/25, 10:01] Luis: qué tal\n", "dos.txt")
        let result = try await analyze([first, second])
        XCTAssertEqual(result.messages, 3)
        XCTAssertFalse(result.codes.contains("identical-source"))
    }

    func testIdenticalInstagramPageIsCountedOnce() async throws {
        let html = "<html><body><div class=\"_a6-g\"><h2 class=\"_a6-h\">Ana</h2><div class=\"_a6-p\">hola</div><div class=\"_a6-o\">25/02/2025 10:00</div></div></body></html>"
        let result = try await analyze([write(html, "message_1.html"), write(html, "copia.html")])
        XCTAssertEqual(result.messages, 1)
        XCTAssertTrue(result.codes.contains("identical-source"))
    }
}
