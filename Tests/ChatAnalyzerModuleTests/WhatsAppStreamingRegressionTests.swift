import Foundation
import XCTest
import ZEUVECore
import ZEUVEStorage
import ZEUVEOperations
#if os(macOS)
import Darwin
#endif
@testable import ChatAnalyzerModule

final class WhatsAppStreamingRegressionTests: XCTestCase {
    private let fixture = """
    línea descartada
    \u{200E}[7/2/25, 0:20:54] Ana: Hola: qué tal
    segunda línea
    [07/02/2025, 12:21 p. m.] Bob: <adjunto: foto.webp>
    7-2-2025, 1:22 p.m. - Ana: imagen omitida
    [7/2/25, 13:23] Ana cambió el asunto
    \u{2066}[7/2/25, 1:24 a. m.] \u{200F}Ana: <attached: STK-1-STICKER.webp>\u{2069}
    """

    private func root() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("whatsapp-stream-test-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    private func zip(_ directory: URL) throws -> URL {
        let destination = try root().appendingPathComponent("chat.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = directory
        process.arguments = ["-q", "-r", destination.path, "."]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return destination
    }

    // Expected normalized messages are fixed independently of the importer and include IDs,
    // timestamps, positions, uncertainty, original date/author, system and attachment fields.
    private func expectedMessages(verified: Bool) throws -> [NormalizedMessage] {
        let conversation = "whatsapp:" + ChatStableID.make(["chat.txt"])
        let formatter = ISO8601DateFormatter()
        func message(_ date: String, _ dateText: String, _ author: String?, _ text: String,
                     _ position: Int, _ type: ChatContentType, _ filename: String? = nil) throws -> NormalizedMessage {
            NormalizedMessage(
                id: ChatStableID.make([conversation, dateText, author ?? "", text, String(position)]),
                conversationID: conversation, timestamp: try XCTUnwrap(formatter.date(from: date)),
                originalDateText: dateText, timeZoneStrategy: "Hora local de WhatsApp",
                author: author ?? "Sistema", text: text, platform: .whatsapp, contentType: type,
                sourceFile: "chat.txt", sourcePosition: position, category: .chat,
                isSystem: author == nil, hasUncertainDate: true,
                attachment: filename.map { .init(path: $0, exists: verified && $0 == "foto.webp", inferredType: type) }
            )
        }
        return try [
            message("2025-02-06T23:20:54Z", "7/2/25, 0:20:54", "Ana", "Hola: qué tal\nsegunda línea", 1, .text),
            message("2025-02-07T00:24:00Z", "7/2/25, 1:24 a. m.", "Ana", "<attached: STK-1-STICKER.webp>", 6, .sticker, "STK-1-STICKER.webp"),
            message("2025-02-07T11:21:00Z", "07/02/2025, 12:21 p. m.", "Bob", "<adjunto: foto.webp>", 3, .image, "foto.webp"),
            message("2025-02-07T12:22:00Z", "7-2-2025, 1:22 p.m.", "Ana", "imagen omitida", 4, .image),
            message("2025-02-07T12:23:00Z", "7/2/25, 13:23", nil, "Ana cambió el asunto", 5, .system)
        ]
    }

    private func assertSummary(_ actual: ChatImportSummary, verified: Bool, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.sourceCount, 1, file: file, line: line)
        XCTAssertEqual(actual.processedFiles, 1, file: file, line: line)
        XCTAssertEqual(actual.recognizedMessages, 5, file: file, line: line)
        XCTAssertEqual(actual.discardedMessages, 1, file: file, line: line)
        XCTAssertEqual(actual.referencedAttachments, 2, file: file, line: line)
        XCTAssertEqual(actual.missingAttachments, verified ? 1 : 0, file: file, line: line)
        XCTAssertEqual(actual.unverifiedAttachments, verified ? 0 : 2, file: file, line: line)
        XCTAssertEqual(actual.unreferencedAttachments, verified ? 1 : 0, file: file, line: line)
        XCTAssertEqual(actual.warnings.map(\.code), verified
            ? ["missing-attachments", "unreferenced-attachments", "ambiguous-dates"]
            : ["unverified-attachments", "ambiguous-dates"], file: file, line: line)
    }

    func testAllTextAndZIPPathsPreserveNormalizedResultsAcrossEncodings() throws {
        let utf8 = Data(fixture.utf8)
        let variants = [
            utf8,
            Data([0xEF, 0xBB, 0xBF]) + utf8,
            Data(fixture.replacingOccurrences(of: "\n", with: "\r\n").utf8),
            try XCTUnwrap(fixture.data(using: .utf16)),
            Data([0xFE, 0xFF]) + (try XCTUnwrap(fixture.data(using: .utf16BigEndian)))
        ]
        let importer = WhatsAppImporter(settings: .init())
        for (index, data) in variants.enumerated() {
            let directory = try root()
            let textURL = directory.appendingPathComponent("chat.txt")
            try data.write(to: textURL)
            let imported = try importer.importText(at: textURL)
            XCTAssertEqual(imported.messages, try expectedMessages(verified: false), "encoding \(index)")
            assertSummary(imported.summary, verified: false)
            for batchSize in [1, 3, 4096] {
                var messages: [NormalizedMessage] = []
                let summary = try importer.streamText(at: textURL, batchSize: batchSize) { messages += $0 }
                XCTAssertEqual(messages.sorted { ($0.timestamp, $0.sourcePosition) < ($1.timestamp, $1.sourcePosition) }, imported.messages)
                assertSummary(summary, verified: false)
            }
            try Data([1]).write(to: directory.appendingPathComponent("foto.webp"))
            try Data([2]).write(to: directory.appendingPathComponent("unreferenced.jpg"))
            let archive = try zip(directory)
            let archived = try importer.importArchive(at: archive)
            XCTAssertEqual(archived.messages, try expectedMessages(verified: true), "ZIP encoding \(index)")
            assertSummary(archived.summary, verified: true)
            var archivedMessages: [NormalizedMessage] = []
            let summary = try importer.streamArchive(at: archive, batchSize: 2) { archivedMessages += $0 }
            XCTAssertEqual(archivedMessages.sorted { ($0.timestamp, $0.sourcePosition) < ($1.timestamp, $1.sourcePosition) }, archived.messages)
            assertSummary(summary, verified: true)
            XCTAssertEqual(try Data(contentsOf: textURL), data)
        }
    }

    func testChunkBoundariesMultibyteCharactersAndLargeMultilineMessage() throws {
        let directory = try root()
        let url = directory.appendingPathComponent("chat.txt")
        let text = "[7/2/25, 10:00] Ana: " + String(repeating: "á🙂", count: 40_000)
            + "\r\ncontinuación\r\n[7/2/25, 11:00] Bob: final"
        try Data(text.utf8).write(to: url)
        let importer = WhatsAppImporter(settings: .init())
        let imported = try importer.importText(at: url)
        XCTAssertEqual(imported.messages.count, 2)
        XCTAssertEqual(imported.messages[0].text, String(repeating: "á🙂", count: 40_000) + "\ncontinuación")
        var streamed: [NormalizedMessage] = []
        _ = try importer.streamText(at: url, batchSize: 1) { streamed += $0 }
        XCTAssertEqual(streamed, imported.messages)
    }

    func testEmptyLinesAndFinalNewlineKeepTheirPositionsAndText() throws {
        let text = "[7/2/25, 10:00] Ana: uno\n\n[7/2/25, 11:00] Bob: dos\n"
        // UTF8 emits actual lines; buffered UTF16 also emits the final empty split.
        // Keep both existing results intact rather than normalizing the decoders.
        let variants: [(Data, String)] = [
            (Data(text.utf8), "dos"),
            (Data(text.replacingOccurrences(of: "\n", with: "\r\n").utf8), "dos"),
            (try XCTUnwrap(text.data(using: .utf16)), "dos\n")
        ]
        for (data, finalText) in variants {
            let url = try root().appendingPathComponent("chat.txt")
            try data.write(to: url)
            let importer = WhatsAppImporter(settings: .init())
            let result = try importer.importText(at: url)
            XCTAssertEqual(result.messages.map(\.text), ["uno\n", finalText])
            XCTAssertEqual(result.messages.map(\.sourcePosition), [0, 2])
            var streamed: [NormalizedMessage] = []
            _ = try importer.streamText(at: url) { streamed += $0 }
            XCTAssertEqual(streamed, result.messages)
        }
    }

    func testBufferedUTF16PreservesExistingCRLFSplittingSemantics() throws {
        // The buffered decoder currently splits on a Character LF. A CRLF is one
        // grapheme, so it remains inside the message. CHAT-4 must not change this.
        let text = "[7/2/25, 10:00] Ana: uno\r\n[7/2/25, 11:00] Bob: dos"
        let directory = try root()
        let url = directory.appendingPathComponent("chat.txt")
        try XCTUnwrap(text.data(using: .utf16)).write(to: url)
        let importer = WhatsAppImporter(settings: .init())
        let expected = "uno\r\n[7/2/25, 11:00] Bob: dos"
        let result = try importer.importText(at: url)
        XCTAssertEqual(result.messages.map(\.text), [expected])
        XCTAssertEqual(result.messages.map(\.sourcePosition), [0])
        var streamed: [NormalizedMessage] = []
        _ = try importer.streamText(at: url) { streamed += $0 }
        XCTAssertEqual(streamed, result.messages)
        let archive = try zip(directory)
        XCTAssertEqual(try importer.importArchive(at: archive).messages, result.messages)
        var archived: [NormalizedMessage] = []
        _ = try importer.streamArchive(at: archive) { archived += $0 }
        XCTAssertEqual(archived, result.messages)
    }

    func testCancellationMidwayPropagatesForTextZIPAndBufferedUTF16() throws {
        for encoding in [String.Encoding.utf8, .utf16] {
            let directory = try root()
            let url = directory.appendingPathComponent("chat.txt")
            try XCTUnwrap(String(repeating: "[7/2/25, 10:00] Ana: hola\n", count: 12_000).data(using: encoding)).write(to: url)
            let archive = try zip(directory)
            for isZIP in [false, true] {
                let token = ChatCancellationToken()
                var count = 0
                let consume: ([NormalizedMessage]) throws -> Void = { batch in
                    count += batch.count
                    token.cancel()
                }
                XCTAssertThrowsError(try {
                    let importer = WhatsAppImporter(settings: .init())
                    if isZIP {
                        _ = try importer.streamArchive(at: archive, batchSize: 128, cancellation: { token.isCancelled }, consume: consume)
                    } else {
                        _ = try importer.streamText(at: url, batchSize: 128, cancellation: { token.isCancelled }, consume: consume)
                    }
                }()) { XCTAssertEqual($0 as? ChatAnalyzerError, .cancelled) }
                XCTAssertEqual(count, 128)
                let counter = ImportCancellationCounter(limit: 512)
                XCTAssertThrowsError(try {
                    let importer = WhatsAppImporter(settings: .init())
                    if isZIP { _ = try importer.importArchive(at: archive, cancellation: { counter.shouldCancel() }) }
                    else { _ = try importer.importText(at: url, cancellation: { counter.shouldCancel() }) }
                }()) { XCTAssertEqual($0 as? ChatAnalyzerError, .cancelled) }
                XCTAssertGreaterThan(counter.count, 512)
            }
        }
    }

    func testSizeLimitAndDownstreamErrorsAreRethrownWithoutPartialSuccess() throws {
        struct DownstreamFailure: Error, Equatable { let id: Int }
        let directory = try root()
        let url = directory.appendingPathComponent("chat.txt")
        try Data(fixture.utf8).write(to: url)
        let archive = try zip(directory)
        var limited = ChatAnalyzerSettings()
        limited.conversationFileMaximumBytes = 10
        let importer = WhatsAppImporter(settings: limited)
        var consumed = false
        let consume: ([NormalizedMessage]) throws -> Void = { _ in consumed = true }
        for action in [
            { _ = try importer.importText(at: url) },
            { _ = try importer.importArchive(at: archive) },
            { _ = try importer.streamText(at: url, consume: consume) },
            { _ = try importer.streamArchive(at: archive, consume: consume) }
        ] {
            XCTAssertThrowsError(try action()) {
                guard case .conversationFileLimit = $0 as? ChatAnalyzerError else { return XCTFail("Error incorrecto: \($0)") }
            }
        }
        XCTAssertFalse(consumed)
        let normal = WhatsAppImporter(settings: .init())
        for batchSize in [1, 4096] {
            for isZIP in [false, true] {
                XCTAssertThrowsError(try {
                    let consume: ([NormalizedMessage]) throws -> Void = { _ in throw DownstreamFailure(id: 42) }
                    if isZIP { _ = try normal.streamArchive(at: archive, batchSize: batchSize, consume: consume) }
                    else { _ = try normal.streamText(at: url, batchSize: batchSize, consume: consume) }
                }()) { XCTAssertEqual($0 as? DownstreamFailure, DownstreamFailure(id: 42)) }
            }
        }
    }

    func testTextGrowingDuringReadStillEnforcesSizeLimit() throws {
        let directory = try root()
        let url = directory.appendingPathComponent("chat.txt")
        let data = Data(String(repeating: "[7/2/25, 10:00] Ana: hola\n", count: 4_000).utf8)
        try data.write(to: url)
        var settings = ChatAnalyzerSettings()
        settings.conversationFileMaximumBytes = Int64(data.count + 1)
        var received = 0
        XCTAssertThrowsError(try WhatsAppImporter(settings: settings).streamText(at: url, batchSize: 128) { batch in
            if received == 0 {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            }
            received += batch.count
        }) {
            guard case .conversationFileLimit = $0 as? ChatAnalyzerError else { return XCTFail("Error incorrecto: \($0)") }
        }
        XCTAssertGreaterThan(received, 0)
        XCTAssertLessThan(received, 8_000)
    }

    func testHalfMillionMessageFullAnalysisBenchmarkWhenRequested() async throws {
        guard ProcessInfo.processInfo.environment["ZEUVE_CHAT_LARGE_BENCHMARK"] == "1" else {
            throw XCTSkip("Benchmark completo opcional; activar ZEUVE_CHAT_LARGE_BENCHMARK=1 en Release.")
        }
        #if os(macOS)
        let directory = try root()
        let url = directory.appendingPathComponent("chat.txt")
        try autoreleasepool {
            try Data(String(repeating: "[7/2/25, 10:00] Ana: mensaje de prueba\n", count: 500_000).utf8).write(to: url)
        }
        let readerTracker = try ChatFootprintTracker()
        let readerStarted = Date()
        let readerSummary = try WhatsAppImporter(settings: .init()).streamText(at: url) { _ in readerTracker.sample() }
        print("CHAT-4 large reader: messages=\(readerSummary.recognizedMessages), peakMiB=\(readerTracker.peak / 1_048_576), seconds=\(Date().timeIntervalSince(readerStarted))")
        XCTAssertEqual(readerSummary.recognizedMessages, 500_000)
        XCTAssertLessThan(readerTracker.peak, 200 * 1_024 * 1_024)
        let tracker = try ChatFootprintTracker()
        let monitor = Task.detached {
            while !Task.isCancelled {
                tracker.sample()
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        defer { monitor.cancel() }
        let coordinator = OperationCoordinator()
        let service = ChatAnalyzerService(
            coordinator: coordinator, history: .init(repository: nil), logger: nil,
            workspaceBaseDirectory: directory.appendingPathComponent("workspaces")
        )
        let input = ChatInput(url: url, kind: .whatsappText, estimatedPlatform: .whatsapp, fingerprint: try .read(url))
        let started = Date()
        let session = try await service.analyze(.init(inputs: [input], settings: .init()))
        defer { session.close() }
        tracker.sample()
        monitor.cancel()
        await monitor.value
        let peak = tracker.peak
        print("CHAT-4 full analysis: messages=\(session.result.messageCount), peakMiB=\(peak / 1_048_576), seconds=\(Date().timeIntervalSince(started))")
        XCTAssertEqual(session.result.messageCount, 500_000)
        XCTAssertEqual(session.result.participantCount, 1)
        XCTAssertLessThan(peak, 1_000 * 1_024 * 1_024)
        let current = await coordinator.current()
        XCTAssertNil(current)
        #else
        throw XCTSkip("La huella física requiere task_info de macOS.")
        #endif
    }

    func testSixtyThousandMessagesHaveBoundedPhysicalFootprintGrowth() throws {
        #if os(macOS)
        for encoding in [String.Encoding.utf8, .utf16] {
            let directory = try root()
            let url = directory.appendingPathComponent("chat.txt")
            try autoreleasepool {
                let text = String(repeating: "[7/2/25, 10:00] Ana: mensaje de prueba\n", count: 60_000)
                try XCTUnwrap(text.data(using: encoding)).write(to: url)
                let warmup = directory.appendingPathComponent("warmup.txt")
                try Data("[7/2/25, 10:00] Ana: hola".utf8).write(to: warmup)
                _ = try WhatsAppImporter(settings: .init()).importText(at: warmup)
            }
            let baseline = try chatPhysicalFootprint()
            var peak = baseline
            var count = 0
            let started = Date()
            let summary = try WhatsAppImporter(settings: .init()).streamText(at: url, batchSize: 512) { batch in
                count += batch.count
                peak = max(peak, try chatPhysicalFootprint())
            }
            peak = max(peak, try chatPhysicalFootprint())
            let growth = peak > baseline ? peak - baseline : 0
            print("CHAT-4 reader: encoding=\(encoding), messages=\(count), growthMiB=\(growth / 1_048_576), peakMiB=\(peak / 1_048_576), seconds=\(Date().timeIntervalSince(started))")
            XCTAssertEqual(count, 60_000)
            XCTAssertEqual(summary.recognizedMessages, 60_000)
            XCTAssertLessThan(growth, 250 * 1_024 * 1_024)
        }
        #else
        throw XCTSkip("La huella física requiere task_info de macOS.")
        #endif
    }
}

#if os(macOS)
private func chatPhysicalFootprint() throws -> UInt64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    guard result == KERN_SUCCESS else { throw NSError(domain: NSMachErrorDomain, code: Int(result)) }
    return info.phys_footprint
}

private final class ChatFootprintTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var storedPeak: UInt64
    init() throws { storedPeak = try chatPhysicalFootprint() }
    func sample() {
        guard let footprint = try? chatPhysicalFootprint() else { return }
        lock.withLock { storedPeak = max(storedPeak, footprint) }
    }
    var peak: UInt64 { lock.withLock { storedPeak } }
}
#endif

private final class ImportCancellationCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    private let limit: Int
    init(limit: Int) { self.limit = limit }
    func shouldCancel() -> Bool {
        lock.withLock {
            calls += 1
            return calls > limit
        }
    }
    var count: Int { lock.withLock { calls } }
}
