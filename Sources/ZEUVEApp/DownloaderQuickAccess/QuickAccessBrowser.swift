import Foundation

/// Only browser identifiers with a known read-only Apple Events contract are accepted.
struct QuickAccessBrowser: Sendable, Equatable {
    enum Family: Sendable { case safari, chromium }

    let bundleIdentifier: String
    let name: String
    let family: Family

    static func resolve(bundleIdentifier: String) -> Self? {
        switch bundleIdentifier {
        case "com.apple.Safari": return .init(bundleIdentifier: bundleIdentifier, name: "Safari", family: .safari)
        case "com.apple.SafariTechnologyPreview": return .init(bundleIdentifier: bundleIdentifier, name: "Safari Technology Preview", family: .safari)
        case "com.brave.Browser": return .init(bundleIdentifier: bundleIdentifier, name: "Brave", family: .chromium)
        case "com.google.Chrome": return .init(bundleIdentifier: bundleIdentifier, name: "Chrome", family: .chromium)
        case "com.microsoft.edgemac": return .init(bundleIdentifier: bundleIdentifier, name: "Edge", family: .chromium)
        case "org.chromium.Chromium": return .init(bundleIdentifier: bundleIdentifier, name: "Chromium", family: .chromium)
        case "com.vivaldi.Vivaldi": return .init(bundleIdentifier: bundleIdentifier, name: "Vivaldi", family: .chromium)
        case "com.operasoftware.Opera": return .init(bundleIdentifier: bundleIdentifier, name: "Opera", family: .chromium)
        default: return nil
        }
    }
}

enum QuickAccessBrowserError: Error, LocalizedError, Equatable {
    case unsupportedBrowser
    case browserClosed
    case noPage
    case permissionDenied
    case timeout
    case unavailable
    case invalidURL

    var errorDescription: String? {
        switch self {
        case .unsupportedBrowser:
            "Pon delante una página de Safari, Brave, Chrome, Edge, Chromium, Vivaldi u Opera y vuelve a pulsar el icono de ZEUVE. Otros navegadores, como Firefox, no ofrecen esta integración."
        case .browserClosed:
            "El navegador se ha cerrado. Abre la página que quieras analizar y vuelve a pulsar el icono de ZEUVE."
        case .noPage:
            "No hay una pestaña web disponible. Abre una página con contenido y vuelve a pulsar el icono de ZEUVE."
        case .permissionDenied:
            "macOS no permite a ZEUVE leer el enlace de la pestaña. Autoriza el navegador en Ajustes del Sistema > Privacidad y seguridad > Automatización y vuelve a intentarlo."
        case .timeout:
            "El navegador no ha respondido a tiempo. Comprueba si macOS espera tu autorización y vuelve a pulsar el icono de ZEUVE."
        case .unavailable:
            "No se ha podido leer la pestaña de este navegador. Comprueba que tenga una página abierta y permita Automatización. Puedes pegar el enlace en el Descargador."
        case .invalidURL:
            "La pestaña debe contener una dirección web HTTP o HTTPS sin credenciales. Las páginas internas, archivos locales y enlaces de otros tipos no se analizan."
        }
    }

    static func appleEvent(code: Int) -> Self {
        switch code {
        case -1743, -10004: .permissionDenied
        case -1712: .timeout
        case -600, -609: .browserClosed
        case -1728: .noPage
        default: .unavailable
        }
    }
}

enum QuickAccessPageURL {
    static func validate(_ text: String?) throws -> URL {
        guard let text, !text.isEmpty else { throw QuickAccessBrowserError.noPage }
        guard text.utf8.count <= 16_384,
              !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              let components = URLComponents(string: text),
              ["https", "http"].contains(components.scheme?.lowercased() ?? ""),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              let url = components.url else { throw QuickAccessBrowserError.invalidURL }
        return url
    }
}

enum QuickAccessPageAction: Equatable {
    case analyze, keepExisting, offerReplacement, waitForOperation

    static func resolve(url: URL, existingInput: String, hasResults: Bool, canAnalyze: Bool) -> Self {
        let input = existingInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if input == url.absoluteString, hasResults { return .keepExisting }
        guard canAnalyze else { return .waitForOperation }
        return input.isEmpty && !hasResults ? .analyze : .offerReplacement
    }
}
