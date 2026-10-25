import AppKit
import Carbon

struct QuickAccessBrowserTarget: Sendable {
    let browser: QuickAccessBrowser
    let processIdentifier: pid_t
}

/// Native, bounded Apple Events addressed to the captured process, without scripts,
/// JavaScript, accessibility, clipboard access or enumeration of other tabs.
actor ActiveBrowserPageReader {
    func readPage(from target: QuickAccessBrowserTarget) throws -> URL {
        try Task.checkCancellation()
        let event = Self.makeReadEvent(target: target)
        let reply: NSAppleEventDescriptor
        do {
            reply = try event.sendEvent(options: [.waitForReply, .canInteract], timeout: 15)
        } catch {
            try Task.checkCancellation()
            // Never display/log the raw error: it can contain a private page URL.
            throw QuickAccessBrowserError.appleEvent(code: (error as NSError).code)
        }
        try Task.checkCancellation()
        if let error = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber)), error.int32Value != 0 {
            throw QuickAccessBrowserError.appleEvent(code: Int(error.int32Value))
        }
        return try QuickAccessPageURL.validate(reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue)
    }

    /// Pure descriptor construction, also exercised by native contract tests.
    nonisolated static func makeReadEvent(target: QuickAccessBrowserTarget) -> NSAppleEventDescriptor {
        let firstWindow = objectSpecifier(
            desiredClass: AEKeyword(cWindow),
            form: AEKeyword(formAbsolutePosition),
            data: NSAppleEventDescriptor(int32: 1),
            container: NSAppleEventDescriptor.null()
        )
        let safari = target.browser.family == .safari
        let tab = property(safari ? 0x63546162 : 0x61635461, of: firstWindow) // cTab / acTa
        let pageURL = property(safari ? 0x7055524C : 0x55524C20, of: tab) // pURL / URL␠
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kAECoreSuite),
            eventID: AEEventID(kAEGetData),
            targetDescriptor: NSAppleEventDescriptor(processIdentifier: target.processIdentifier),
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        event.setParam(pageURL, forKeyword: AEKeyword(keyDirectObject))
        return event
    }

    private nonisolated static func property(_ code: AEKeyword, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        objectSpecifier(
            desiredClass: AEKeyword(typeProperty),
            form: AEKeyword(formPropertyID),
            data: NSAppleEventDescriptor(typeCode: code),
            container: container
        )
    }

    private nonisolated static func objectSpecifier(
        desiredClass: AEKeyword,
        form: AEKeyword,
        data: NSAppleEventDescriptor,
        container: NSAppleEventDescriptor
    ) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: desiredClass), forKeyword: AEKeyword(keyAEDesiredClass))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: form), forKeyword: AEKeyword(keyAEKeyForm))
        record.setDescriptor(data, forKeyword: AEKeyword(keyAEKeyData))
        record.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        return record.coerce(toDescriptorType: DescType(typeObjectSpecifier))!
    }
}
