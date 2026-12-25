import Foundation

/// Reproduce el nombre que dará cada motor, para que la vista previa coincida con el archivo final.
/// Mantener alineado con `YTDLPDownloadCommandBuilder.outputTemplate`.
public struct DownloadExpectedFilename: Sendable {
    public init() {}

    public func base(
        for item: UniversalDownloadItem,
        settings: UniversalDownloadSettings,
        uploader: String? = nil,
        publicationDate: Date? = nil
    ) -> String {
        let policy = DownloadFilenamePolicy()
        // Los recursos de página, las galerías y las descargas directas usan el título tal cual.
        guard item.engineKind == .ytDLP, !item.isPageDiscovered else {
            return (try? policy.sanitize(item.outputFilenameBase ?? item.title, maximumUTF8Bytes: 170)) ?? "resultado"
        }
        let index = settings.numberPlaylistItems
            ? item.playlistIndex.map { String(format: "%04d - ", $0) } ?? ""
            : ""
        let id = "[\(engineIdentifier(item.canonicalID))]"
        let raw: String
        switch settings.filenamePreset {
        case .title:
            raw = index + field(item.title, 180)
        case .titleAndID:
            raw = index + field(item.title, 160) + " " + id
        case .dateAndTitle:
            raw = index + (publicationDate.map(dateText) ?? "fecha") + " - " + field(item.title, 150) + " " + id
        case .channelAndTitle:
            raw = index + field(uploader ?? "canal", 60) + " - " + field(item.title, 120) + " " + id
        case .playlistIndexAndTitle:
            raw = index + field(item.title, 150) + " " + id
        case .playlistAndIndexAndTitle:
            raw = index + field(item.title, 140) + " " + id
        }
        return (try? policy.sanitize(raw, maximumUTF8Bytes: 220)) ?? "resultado"
    }

    /// `canonicalID` antepone el servicio («youtube:abc»); el motor escribe solo «abc».
    private func engineIdentifier(_ canonicalID: String) -> String {
        guard let separator = canonicalID.firstIndex(of: ":") else { return engineCharacters(canonicalID) }
        return engineCharacters(String(canonicalID[canonicalID.index(after: separator)...]))
    }

    private func field(_ value: String, _ maximumBytes: Int) -> String {
        var result = value
        while result.utf8.count > maximumBytes, !result.isEmpty { result.unicodeScalars.removeLast() }
        return engineCharacters(result)
    }

    /// yt-dlp cambia los caracteres reservados por sus equivalentes de ancho completo.
    private func engineCharacters(_ value: String) -> String {
        let withoutTimes = value.replacingOccurrences(
            of: "(?<=[0-9]):(?=[0-9])", with: "_", options: .regularExpression
        )
        return String(String.UnicodeScalarView(withoutTimes.unicodeScalars.compactMap { scalar in
            switch scalar {
            case "/": return "\u{29F8}"
            case "\\": return "\u{29F9}"
            case "\n": return " "
            case "\"", "*", ":", "<", ">", "?", "|": return UnicodeScalar(scalar.value + 0xFEE0)
            default: return scalar.value < 32 || scalar.value == 127 ? nil : scalar
            }
        }))
    }

    private func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
