import Foundation

public struct CleanerLaunchScanResult: Sendable {
    public let candidates: [CleanerCandidate]
    public let inaccessible: [String]
}

public final class CleanerLaunchItemScanner: @unchecked Sendable {
    private let fileManager: FileManager
    private let roots: [URL]
    private let volumesRoot: URL

    public init(fileManager: FileManager = .default, roots: [URL]? = nil, volumesRoot: URL = URL(fileURLWithPath: "/Volumes")) {
        self.volumesRoot = volumesRoot
        self.fileManager = fileManager
        self.roots = roots ?? [
            fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents"),
            URL(fileURLWithPath: "/Library/LaunchAgents"),
            URL(fileURLWithPath: "/Library/LaunchDaemons"),
        ]
    }

    public func scan() -> CleanerLaunchScanResult {
        var candidates: [CleanerCandidate] = []
        var inaccessible: [String] = []
        for root in roots where fileManager.fileExists(atPath: root.path) {
            if Task.isCancelled { break }
            guard let urls = try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else {
                inaccessible.append(root.path)
                continue
            }
            for url in urls where url.pathExtension.lowercased() == "plist" {
                if Task.isCancelled { break }
                guard let data = try? Data(contentsOf: url),
                      let dictionary = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else { continue }
                let program = (dictionary["Program"] as? String) ?? (dictionary["ProgramArguments"] as? [String])?.first
                guard let program, program.hasPrefix("/"), !fileManager.fileExists(atPath: program) else { continue }
                let associated = (dictionary["AssociatedBundleIdentifiers"] as? [String])?.first
                let fingerprint = CleanerFileInspection.fingerprint(at: url, fileManager: fileManager)
                let systemLocation = root.path.hasPrefix("/Library/")
                let disconnected = isOnDisconnectedVolume(program)
                candidates.append(.init(
                    url: url,
                    category: .launchItem,
                    associatedBundleID: associated,
                    evidences: [disconnected
                        ? .init(strength: .heuristic, explanation: "La entrada de inicio apunta a un disco que ahora no está conectado.")
                        : .init(strength: .strong, explanation: "La entrada de inicio apunta a un ejecutable absoluto que ya no existe.")],
                    confidence: disconnected ? .low : .high,
                    status: disconnected ? .applicationUnavailable : .possibleResidue,
                    risk: systemLocation ? .high : .medium,
                    logicalSize: fingerprint?.logicalSize,
                    allocatedSize: fingerprint?.allocatedSize,
                    requiresAdministrator: systemLocation,
                    consequence: disconnected
                        ? "No se puede comprobar hasta que conectes el disco. No se ofrece para retirar."
                        : "Entrada de inicio rota. Revisa el servicio antes de retirarlo.",
                    fingerprint: fingerprint
                ))
            }
        }
        return .init(candidates: candidates, inaccessible: inaccessible)
    }

    /// Un programa ausente en un volumen sin montar no demuestra que sobre la entrada.
    private func isOnDisconnectedVolume(_ program: String) -> Bool {
        let base = volumesRoot.standardizedFileURL.pathComponents
        let components = URL(fileURLWithPath: program).standardizedFileURL.pathComponents
        guard components.count > base.count, Array(components.prefix(base.count)) == base else { return false }
        return !fileManager.fileExists(atPath: volumesRoot.appendingPathComponent(components[base.count]).path)
    }
}
