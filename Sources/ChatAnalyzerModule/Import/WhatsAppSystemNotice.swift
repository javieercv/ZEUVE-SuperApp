import Foundation

/// Reconoce los avisos que WhatsApp mezcla con los mensajes para no contarlos como participantes.
enum WhatsAppSystemNotice {
    /// Frases inequívocas: no forman parte del nombre de una persona.
    private static let phrases = [
        "cambio el asunto", "cambiaste el asunto", "cambio el nombre del grupo", "cambiaste el nombre del grupo",
        "cambio la descripcion", "cambiaste la descripcion", "cambio el icono", "cambiaste el icono",
        "cambio la foto del grupo", "cambiaste la foto del grupo", "cambio los ajustes", "cambiaste los ajustes",
        "cambio su numero de telefono", "creo el grupo", "creaste el grupo", "salio del grupo",
        "se unio usando", "te uniste usando", "extremo a extremo", "cambio tu codigo de seguridad", "codigo de seguridad con",
        "changed the subject", "changed the group", "changed this group", "changed the settings",
        "changed their phone number", "created group", "created the group", "created this group",
        "joined using", "end-to-end encrypted", "security code with", "your security code"
    ]
    /// Frases más corrientes: solo valen cuando la propia marca invisible de WhatsApp señala un aviso.
    private static let markedPhrases = [
        " anadio a ", " te anadio", "anadiste a ", " elimino a ", "eliminaste a ", " salio", "saliste",
        "mensajes temporales", "fijo un mensaje", "fijaste un mensaje", "ahora es admin", "ahora eres admin",
        " added ", " removed ", " left", "disappearing messages", "pinned a message", "now an admin"
    ]

    static func isNoticeInsteadOfAuthor(_ candidate: String) -> Bool {
        let value = folded(candidate)
        return phrases.contains(where: value.contains)
    }

    /// iOS escribe los avisos como «Grupo: aviso», con una marca invisible al principio del texto.
    static func isMarkedNotice(rawText: String, text: String) -> Bool {
        guard rawText.first(where: { !$0.isWhitespace })?.unicodeScalars.first == "\u{200E}", !text.hasPrefix("<") else { return false }
        let value = " " + folded(text)
        return phrases.contains(where: value.contains) || markedPhrases.contains(where: value.contains)
    }

    private static func folded(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
    }
}
