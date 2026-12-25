import CryptoKit
import ZEUVECore
import Foundation

public struct WhatsAppInspection: Sendable, Equatable {
    public let catalog: ChatArchiveCatalog
    public let textCandidates: [String]
    public let validTextCandidates: [String]
    public init(catalog: ChatArchiveCatalog, textCandidates: [String], validTextCandidates: [String]) {
        self.catalog = catalog; self.textCandidates = textCandidates; self.validTextCandidates = validTextCandidates
    }
}

public struct WhatsAppImportResult: Sendable, Equatable {
    public let messages: [NormalizedMessage]
    public let summary: ChatImportSummary
    public let selectedTextPath: String
}

public struct WhatsAppImporter: Sendable {
    private static let headerRegex = ChatRegularExpression(#"^\s*(\d{1,2}[./-]\d{1,2}[./-]\d{2,4}[,\s]+\d{1,2}:\d{2}(?::\d{2})?\s*(?:[aApP]\.?\s*[mM]\.?)?)\s*[-–—]\s*(.*)$"#)
    private static let attachmentRegex = ChatRegularExpression(#"(?i)<\s*(?:adjunto|attached)\s*:\s*([^>]+)>"#)
    private static let directionRegex = ChatRegularExpression(#"[\u200E\u200F\u202A-\u202E\u2066-\u2069]"#)

    public let settings: ChatAnalyzerSettings
    public init(settings: ChatAnalyzerSettings) { self.settings = settings }

    public func inspectArchive(at url: URL, cancellation: @Sendable () -> Bool = { false }) throws -> WhatsAppInspection {
        let reader = ChatArchiveReader(url: url, limits: settings.archiveLimits)
        let catalog = try reader.catalog(cancellation: cancellation)
        let candidates = catalog.entries
            .filter { !$0.isDirectory && $0.path.lowercased().hasSuffix(".txt") }
            .map(\.path)
        let samples = try reader.readPrefixes(paths: Set(candidates), maximumBytesPerEntry: 256 * 1_024, cancellation: cancellation)
        let valid = candidates.filter { path in
            guard let data = samples[path], let text = ChatTextDecoder.decode(data) else { return false }
            return text.split(whereSeparator: \.isNewline).prefix(100).contains { parseHeader(String($0)) != nil }
        }
        return WhatsAppInspection(catalog: catalog, textCandidates: candidates, validTextCandidates: valid)
    }

    public func importArchive(
        at url: URL,
        selectedTextPath: String? = nil,
        cancellation: @Sendable () -> Bool = { false }
    ) throws -> WhatsAppImportResult {
        let inspection = try inspectArchive(at: url, cancellation: cancellation)
        let selected: String
        if let selectedTextPath {
            guard inspection.validTextCandidates.contains(selectedTextPath) else { throw ChatAnalyzerError.whatsappTextNotFound }
            selected = selectedTextPath
        } else if inspection.validTextCandidates.count == 1 {
            selected = inspection.validTextCandidates[0]
        } else if inspection.validTextCandidates.isEmpty {
            throw ChatAnalyzerError.whatsappTextNotFound
        } else {
            throw ChatAnalyzerError.multipleWhatsAppTexts(inspection.validTextCandidates)
        }

        if let entry = inspection.catalog.entries.first(where: { $0.path == selected }) {
            try validateConversationFileSize(entry.size, name: URL(fileURLWithPath: selected).lastPathComponent)
        }

        let reader = ChatArchiveReader(url: url, limits: settings.archiveLimits)
        return try parse(
            sourceFile: selected,
            archiveEntries: inspection.catalog.entries,
            attachmentsVerified: true,
            initialWarnings: inspection.catalog.warnings,
            cancellation: cancellation
        ) { consume in
            let decoder = ChatStreamingLineDecoder()
            try reader.stream(path: selected, maximumBytesPerEntry: settings.conversationFileMaximumBytes, cancellation: cancellation) { chunk in
                try autoreleasepool {
                    if cancellation() { throw ChatAnalyzerError.cancelled }
                    try decoder.append(chunk, consume: consume)
                }
            }
            try autoreleasepool { try decoder.finish(consume: consume) }
        }
    }

    public func importText(at url: URL, cancellation: @Sendable () -> Bool = { false }) throws -> WhatsAppImportResult {
        let fingerprint = try FileFingerprintSnapshot.read(url)
        try validateConversationFileSize(fingerprint.size, name: url.lastPathComponent)
        return try parse(
            sourceFile: url.lastPathComponent,
            archiveEntries: [],
            attachmentsVerified: false,
            initialWarnings: [],
            cancellation: cancellation
        ) { consume in
            let decoder = ChatStreamingLineDecoder()
            let handle: FileHandle
            do { handle = try FileHandle(forReadingFrom: url) }
            catch { throw ChatAnalyzerError.unreadableFile(url.lastPathComponent) }
            defer { try? handle.close() }
            var total: Int64 = 0
            while true {
                let hasChunk = try autoreleasepool {
                    if cancellation() { throw ChatAnalyzerError.cancelled }
                    let chunk: Data
                    do { chunk = try handle.read(upToCount: 64 * 1_024) ?? Data() }
                    catch { throw ChatAnalyzerError.unreadableFile(url.lastPathComponent) }
                    if chunk.isEmpty { return false }
                    let addition = total.addingReportingOverflow(Int64(chunk.count))
                    if addition.overflow { throw ChatAnalyzerError.unreadableFile(url.lastPathComponent) }
                    total = addition.partialValue
                    if let maximum = settings.conversationFileMaximumBytes, total > maximum {
                        throw ChatAnalyzerError.conversationFileLimit(name: url.lastPathComponent, size: total, maximum: maximum)
                    }
                    try decoder.append(chunk, consume: consume)
                    return true
                }
                if !hasChunk { break }
            }
            try autoreleasepool { try decoder.finish(consume: consume) }
        }
    }

    public func streamArchive(
        at url: URL,
        selectedTextPath: String? = nil,
        batchSize: Int = 4_096,
        cancellation: @Sendable () -> Bool = { false },
        consume: @escaping ([NormalizedMessage]) throws -> Void
    ) throws -> ChatImportSummary {
        let inspection = try inspectArchive(at: url, cancellation: cancellation)
        let selected: String
        if let selectedTextPath {
            guard inspection.validTextCandidates.contains(selectedTextPath) else { throw ChatAnalyzerError.whatsappTextNotFound }
            selected = selectedTextPath
        } else if inspection.validTextCandidates.count == 1 {
            selected = inspection.validTextCandidates[0]
        } else if inspection.validTextCandidates.isEmpty {
            throw ChatAnalyzerError.whatsappTextNotFound
        } else {
            throw ChatAnalyzerError.multipleWhatsAppTexts(inspection.validTextCandidates)
        }
        if let entry = inspection.catalog.entries.first(where: { $0.path == selected }) {
            try validateConversationFileSize(entry.size, name: URL(fileURLWithPath: selected).lastPathComponent)
        }
        let reader = ChatArchiveReader(url: url, limits: settings.archiveLimits)
        var buffer: [NormalizedMessage] = []
        buffer.reserveCapacity(max(1, batchSize))
        let result = try parse(
            sourceFile: selected,
            archiveEntries: inspection.catalog.entries,
            attachmentsVerified: true,
            initialWarnings: inspection.catalog.warnings,
            cancellation: cancellation,
            collectMessages: false,
            emit: { message in
                buffer.append(message)
                if buffer.count >= max(1, batchSize) {
                    try consume(buffer)
                    buffer.removeAll(keepingCapacity: true)
                }
            }
        ) { lineConsumer in
            let decoder = ChatStreamingLineDecoder()
            try reader.stream(path: selected, maximumBytesPerEntry: settings.conversationFileMaximumBytes, cancellation: cancellation) { chunk in
                try autoreleasepool {
                    if cancellation() { throw ChatAnalyzerError.cancelled }
                    try decoder.append(chunk, consume: lineConsumer)
                }
            }
            try autoreleasepool { try decoder.finish(consume: lineConsumer) }
        }
        if !buffer.isEmpty { try autoreleasepool { try consume(buffer) } }
        return result.summary
    }

    public func streamText(
        at url: URL,
        batchSize: Int = 4_096,
        cancellation: @Sendable () -> Bool = { false },
        consume: @escaping ([NormalizedMessage]) throws -> Void
    ) throws -> ChatImportSummary {
        let fingerprint = try FileFingerprintSnapshot.read(url)
        try validateConversationFileSize(fingerprint.size, name: url.lastPathComponent)
        var buffer: [NormalizedMessage] = []
        buffer.reserveCapacity(max(1, batchSize))
        let result = try parse(
            sourceFile: url.lastPathComponent,
            archiveEntries: [],
            attachmentsVerified: false,
            initialWarnings: [],
            cancellation: cancellation,
            collectMessages: false,
            emit: { message in
                buffer.append(message)
                if buffer.count >= max(1, batchSize) {
                    try consume(buffer)
                    buffer.removeAll(keepingCapacity: true)
                }
            }
        ) { lineConsumer in
            let decoder = ChatStreamingLineDecoder()
            let handle: FileHandle
            do { handle = try FileHandle(forReadingFrom: url) }
            catch { throw ChatAnalyzerError.unreadableFile(url.lastPathComponent) }
            defer { try? handle.close() }
            var total: Int64 = 0
            while true {
                let hasChunk = try autoreleasepool {
                    if cancellation() { throw ChatAnalyzerError.cancelled }
                    let chunk: Data
                    do { chunk = try handle.read(upToCount: 64 * 1_024) ?? Data() }
                    catch { throw ChatAnalyzerError.unreadableFile(url.lastPathComponent) }
                    if chunk.isEmpty { return false }
                    let addition = total.addingReportingOverflow(Int64(chunk.count))
                    if addition.overflow { throw ChatAnalyzerError.unreadableFile(url.lastPathComponent) }
                    total = addition.partialValue
                    if let maximum = settings.conversationFileMaximumBytes, total > maximum {
                        throw ChatAnalyzerError.conversationFileLimit(name: url.lastPathComponent, size: total, maximum: maximum)
                    }
                    try decoder.append(chunk, consume: lineConsumer)
                    return true
                }
                if !hasChunk { break }
            }
            try autoreleasepool { try decoder.finish(consume: lineConsumer) }
        }
        if !buffer.isEmpty { try autoreleasepool { try consume(buffer) } }
        return result.summary
    }

    /// Huella del texto de la conversación, para reconocer la misma exportación añadida dos veces.
    func contentDigest(of input: ChatInput, selectedTextPath: String?, cancellation: @Sendable () -> Bool) throws -> String? {
        var hasher = SHA256()
        if input.kind == .zip {
            let inspection = try inspectArchive(at: input.url, cancellation: cancellation)
            guard let selected = selectedTextPath ?? (inspection.validTextCandidates.count == 1 ? inspection.validTextCandidates[0] : nil) else { return nil }
            try ChatArchiveReader(url: input.url, limits: settings.archiveLimits)
                .stream(path: selected, maximumBytesPerEntry: settings.conversationFileMaximumBytes, cancellation: cancellation) { hasher.update(data: $0) }
        } else {
            let handle = try FileHandle(forReadingFrom: input.url)
            defer { try? handle.close() }
            while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
                if cancellation() { throw ChatAnalyzerError.cancelled }
                hasher.update(data: chunk)
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func validateConversationFileSize(_ size: Int64, name: String) throws {
        guard let maximum = settings.conversationFileMaximumBytes, size > maximum else { return }
        throw ChatAnalyzerError.conversationFileLimit(name: name, size: size, maximum: maximum)
    }

    private func parse(
        sourceFile: String,
        archiveEntries: [ChatArchiveEntry],
        attachmentsVerified: Bool,
        initialWarnings: [ChatImportWarning],
        cancellation: @Sendable () -> Bool,
        collectMessages: Bool = true,
        emit: ((NormalizedMessage) throws -> Void)? = nil,
        produceLines: (_ consume: (String) throws -> Void) throws -> Void
    ) throws -> WhatsAppImportResult {
        var messages: [NormalizedMessage] = []
        var recognizedMessages = 0
        var missingAttachments = 0
        var hasUncertainDate = false
        var warnings = initialWarnings
        var current: ParsedMessage?
        var discarded = 0
        var linePosition = 0
        let conversationID = "whatsapp:" + ChatStableID.make([sourceFile])
        let existingByBasename = Dictionary(
            grouping: archiveEntries.filter { !$0.isDirectory },
            by: { URL(fileURLWithPath: $0.path).lastPathComponent.lowercased() }
        )
        var referenced = Set<String>()

        func flush() throws {
            guard let item = current else { return }
            let attachmentName = Self.attachmentName(in: item.text)
            let attachmentEntry = attachmentName.flatMap { existingByBasename[$0.lowercased()]?.first }
            if let attachmentName { referenced.insert(attachmentName.lowercased()) }
            let type = ChatContentClassifier.classify(text: item.text, attachmentName: attachmentName)
            let attachment = attachmentName.map {
                ChatAttachmentReference(path: $0, exists: attachmentsVerified && attachmentEntry != nil, inferredType: type)
            }
            let id = ChatStableID.make([conversationID, item.dateText, item.author ?? "", item.text, String(item.position)])
            let message = NormalizedMessage(
                id: id,
                conversationID: conversationID,
                timestamp: item.date,
                originalDateText: item.dateText,
                timeZoneStrategy: "Hora local de WhatsApp",
                author: item.author ?? "Sistema",
                text: item.text,
                platform: .whatsapp,
                contentType: item.author == nil ? .system : type,
                sourceFile: sourceFile,
                sourcePosition: item.position,
                category: .chat,
                isSystem: item.author == nil,
                hasUncertainDate: item.uncertainDate,
                attachment: attachment
            )
            recognizedMessages += 1
            if attachmentsVerified, attachment != nil, attachment?.exists == false { missingAttachments += 1 }
            hasUncertainDate = hasUncertainDate || item.uncertainDate
            if collectMessages { messages.append(message) }
            try emit?(message)
        }

        if cancellation() { throw ChatAnalyzerError.cancelled }
        let dateOrder = try Self.dateOrder(fallback: settings.numericDateOrder, produceLines: produceLines)
        if cancellation() { throw ChatAnalyzerError.cancelled }
        try withoutActuallyEscaping(cancellation) { cancellation in
            try produceLines { rawLine in
                if cancellation() { throw ChatAnalyzerError.cancelled }
                let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
                if let header = Self.parseHeader(line, dateOrder: dateOrder) {
                    try flush()
                    current = ParsedMessage(
                        date: header.date,
                        dateText: header.dateText,
                        uncertainDate: header.uncertainDate,
                        author: header.author,
                        text: header.text,
                        position: linePosition
                    )
                } else if current != nil {
                    current?.text += "\n" + line
                } else if !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    discarded += 1
                }
                linePosition += 1
            }
        }
        try autoreleasepool { try flush() }
        guard recognizedMessages > 0 else { throw ChatAnalyzerError.whatsappNoMessages }
        if collectMessages { messages.sort { ($0.timestamp, $0.sourcePosition) < ($1.timestamp, $1.sourcePosition) } }

        let missing = attachmentsVerified ? missingAttachments : 0
        let unverified = attachmentsVerified ? 0 : referenced.count
        let mediaEntries = archiveEntries.filter { !$0.isDirectory && !$0.path.lowercased().hasSuffix(".txt") }
        let unreferenced = attachmentsVerified
            ? mediaEntries.filter { !referenced.contains(URL(fileURLWithPath: $0.path).lastPathComponent.lowercased()) }.count
            : 0
        if missing > 0 {
            warnings.append(.init(code: "missing-attachments", message: "\(missing == 1 ? "Falta 1 adjunto referenciado" : "Faltan \(missing.formatted()) adjuntos referenciados")."))
        }
        if unverified > 0 {
            warnings.append(.init(
                code: "unverified-attachments",
                message: "Sin comprobar: \(SpanishCount.text(unverified, "adjunto", "adjuntos")), porque solo se ha seleccionado el TXT."
            ))
        }
        if unreferenced > 0 {
            warnings.append(.init(code: "unreferenced-attachments", message: "Hay \(SpanishCount.text(unreferenced, "adjunto no vinculado", "adjuntos no vinculados")) a un mensaje reconocido."))
        }
        if let warning = dateOrder.warning(
            name: URL(fileURLWithPath: sourceFile).lastPathComponent,
            settings: settings.numericDateOrder,
            hasUncertainDates: hasUncertainDate
        ) { warnings.append(warning) }

        var summary = ChatImportSummary()
        summary.sourceCount = 1
        summary.processedFiles = 1
        summary.recognizedMessages = recognizedMessages
        summary.discardedMessages = discarded
        summary.referencedAttachments = referenced.count
        summary.missingAttachments = missing
        summary.unverifiedAttachments = unverified
        summary.unreferencedAttachments = unreferenced
        summary.warnings = warnings
        return WhatsAppImportResult(messages: messages, summary: summary, selectedTextPath: sourceFile)
    }

    private struct ParsedMessage {
        let date: Date
        let dateText: String
        let uncertainDate: Bool
        let author: String?
        var text: String
        let position: Int
    }

    private struct Header {
        let date: Date
        let dateText: String
        let uncertainDate: Bool
        let author: String?
        let text: String
    }

    private struct DateOrderDecided: Error {}

    /// Recorre antes el archivo hasta saber en qué orden escribe las fechas; no guarda ningún mensaje.
    private static func dateOrder(
        fallback: AmbiguousNumericDateOrder,
        produceLines: (_ consume: (String) throws -> Void) throws -> Void
    ) throws -> ChatNumericDateOrder {
        var evidence = ChatNumericDateEvidence()
        var seen = Set<String>()
        do {
            try produceLines { line in
                guard let date = WhatsAppDateParser.leadingNumericDate(line), !seen.contains(date.text),
                      parseHeader(line, dateOrder: .init(order: fallback, source: .settings)) != nil else { return }
                seen.insert(date.text)
                evidence.add(first: date.first, second: date.second, year: date.year)
                if evidence.isDecisive { throw DateOrderDecided() }
            }
        } catch is DateOrderDecided {}
        return evidence.resolved(fallback: fallback)
    }

    private func parseHeader(_ line: String) -> Header? {
        Self.parseHeader(line, dateOrder: .init(order: settings.numericDateOrder, source: .settings))
    }

    private static func parseHeader(_ line: String, dateOrder: ChatNumericDateOrder) -> Header? {
        let cleaned = directionRegex.value.stringByReplacingMatches(
            in: line, range: NSRange(line.startIndex..., in: line), withTemplate: ""
        )
        let dateText: String
        let remainder: String
        if cleaned.hasPrefix("["), let close = cleaned.firstIndex(of: "]") {
            dateText = String(cleaned[cleaned.index(after: cleaned.startIndex)..<close])
            remainder = String(cleaned[cleaned.index(after: close)...]).trimmingCharacters(in: .whitespaces)
        } else {
            guard let match = headerRegex.value.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)),
                  match.range.location != NSNotFound,
                  let dateRange = Range(match.range(at: 1), in: cleaned),
                  let restRange = Range(match.range(at: 2), in: cleaned) else { return nil }
            dateText = String(cleaned[dateRange]); remainder = String(cleaned[restRange])
        }
        guard let parsed = WhatsAppDateParser.parse(dateText, order: dateOrder) else { return nil }
        if let colon = remainder.firstIndex(of: ":") {
            let candidate = String(remainder[..<colon]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !candidate.isEmpty && candidate.count <= 200 && !WhatsAppSystemNotice.isNoticeInsteadOfAuthor(candidate) {
                let text = String(remainder[remainder.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                let isNotice = WhatsAppSystemNotice.isMarkedNotice(rawText: rawText(in: line), text: text)
                return Header(
                    date: parsed.date,
                    dateText: dateText,
                    uncertainDate: parsed.uncertain,
                    author: isNotice ? nil : candidate,
                    text: text
                )
            }
        }
        return Header(date: parsed.date, dateText: dateText, uncertainDate: parsed.uncertain, author: nil, text: remainder)
    }

    /// Texto tras «autor:» en la línea original, con las marcas invisibles que el resto del análisis retira.
    private static func rawText(in line: String) -> String {
        let rest: Substring
        if let close = line.firstIndex(of: "]") { rest = line[line.index(after: close)...] }
        else if let dash = line.range(of: " - ") { rest = line[dash.upperBound...] }
        else { return "" }
        guard let colon = rest.firstIndex(of: ":") else { return "" }
        return String(rest[rest.index(after: colon)...])
    }

    private static func attachmentName(in text: String) -> String? {
        guard let match = attachmentRegex.value.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private final class ChatStreamingLineDecoder {
    private enum Mode { case undecided, utf8, buffered }
    private var mode: Mode = .undecided
    private var pending = Data()
    private var buffered = Data()

    func append(_ chunk: Data, consume: (String) throws -> Void) throws {
        guard !chunk.isEmpty else { return }
        switch mode {
        case .buffered:
            buffered.append(chunk)
        case .utf8:
            pending.append(chunk)
            try emitUTF8Lines(consume: consume)
        case .undecided:
            pending.append(chunk)
            try decideModeIfPossible(final: false, consume: consume)
        }
    }

    func finish(consume: (String) throws -> Void) throws {
        if mode == .undecided { try decideModeIfPossible(final: true, consume: consume) }
        switch mode {
        case .utf8:
            if !pending.isEmpty {
                try consume(Self.decodeLine(pending))
                pending.removeAll(keepingCapacity: false)
            }
        case .buffered:
            guard let text = ChatTextDecoder.decode(buffered) else { return }
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            for start in stride(from: 0, to: lines.count, by: 256) {
                try autoreleasepool {
                    for line in lines[start..<min(start + 256, lines.count)] {
                        try consume(String(line))
                    }
                }
            }
            buffered.removeAll(keepingCapacity: false)
        case .undecided:
            break
        }
    }

    private func decideModeIfPossible(final: Bool, consume: (String) throws -> Void) throws {
        guard pending.count >= 2 || final else { return }
        if pending.starts(with: [0xFF, 0xFE]) || pending.starts(with: [0xFE, 0xFF]) {
            mode = .buffered
            buffered.append(pending)
            pending.removeAll(keepingCapacity: false)
            return
        }
        guard pending.count >= 3 || final else { return }
        mode = .utf8
        if pending.starts(with: [0xEF, 0xBB, 0xBF]) { pending.removeFirst(3) }
        try emitUTF8Lines(consume: consume)
    }

    private func emitUTF8Lines(consume: (String) throws -> Void) throws {
        while let newline = pending.firstIndex(of: 0x0A) {
            let line = pending.subdata(in: pending.startIndex..<newline)
            pending.removeSubrange(pending.startIndex...newline)
            try consume(Self.decodeLine(line))
        }
    }

    private static func decodeLine(_ data: Data) -> String {
        String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? String(decoding: data, as: UTF8.self)
    }
}

private enum WhatsAppDateParser {
    private static let dateRegex = ChatRegularExpression(#"^\s*(\d{1,2})[./-](\d{1,2})[./-](\d{2,4})[,\s]+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([aApP][mM])?\s*$"#)
    private static let markerRegex = ChatRegularExpression(#"(?i)(a|p)\.\s*m\."#)
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid") ?? .current
        return calendar
    }()

    /// Lectura rápida del día al principio de una línea, sin expresiones regulares, para la pasada previa.
    static func leadingNumericDate(_ line: String) -> (text: String, first: Int, second: Int, year: Int)? {
        var text = ""
        for scalar in line.unicodeScalars {
            switch scalar {
            case "0"..."9", ".", "/", "-": text.unicodeScalars.append(scalar)
            case "[", " ", "\u{200E}", "\u{200F}", "\u{202A}"..."\u{202E}", "\u{2066}"..."\u{2069}", "\u{FEFF}":
                if text.isEmpty { continue }
                return components(text)
            default: return components(text)
            }
            if text.utf8.count > 10 { return nil }
        }
        return nil
    }

    private static func components(_ text: String) -> (text: String, first: Int, second: Int, year: Int)? {
        let parts = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return (text, parts[0], parts[1], ChatNumericDate.fullYear(parts[2]))
    }

    static func parse(_ raw: String, order: ChatNumericDateOrder) -> (date: Date, uncertain: Bool)? {
        let spaced = raw.replacingOccurrences(of: "\u{00A0}", with: " ")
        let normalized = markerRegex.value.stringByReplacingMatches(
            in: spaced, range: NSRange(spaced.startIndex..., in: spaced), withTemplate: "$1m"
        )
        guard let match = dateRegex.value.firstMatch(in: normalized, range: NSRange(normalized.startIndex..., in: normalized)),
              match.range.location != NSNotFound else { return nil }
        let ns = normalized as NSString
        func number(_ index: Int) -> Int? {
            match.range(at: index).location == NSNotFound ? nil : Int(ns.substring(with: match.range(at: index)))
        }
        guard let first = number(1), let second = number(2), let shortYear = number(3), var hour = number(4), let minute = number(5) else { return nil }
        let secondValue = number(6) ?? 0
        let marker = match.range(at: 7).location == NSNotFound ? nil : ns.substring(with: match.range(at: 7)).lowercased()
        let year = ChatNumericDate.fullYear(shortYear)
        guard let resolved = ChatNumericDate.resolve(first: first, second: second, year: year, using: order) else { return nil }
        if marker == "pm" && hour < 12 { hour += 12 }
        if marker == "am" && hour == 12 { hour = 0 }
        guard hour < 24, minute < 60, secondValue < 60 else { return nil }
        let components = DateComponents(
            calendar: calendar,
            timeZone: calendar.timeZone,
            year: year,
            month: resolved.month,
            day: resolved.day,
            hour: hour,
            minute: minute,
            second: secondValue
        )
        guard let date = calendar.date(from: components) else { return nil }
        return (date, resolved.uncertain)
    }
}
