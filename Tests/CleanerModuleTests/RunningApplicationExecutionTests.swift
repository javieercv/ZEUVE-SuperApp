import Foundation
import Testing
import ZEUVEOperations
@testable import CleanerModule

private final class LiveCleanerIdentity: CleanerAppIdentityProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var runningIDs: Set<String> = []
    private var runningURLs: [URL] = []
    func identity(for url: URL) -> CleanerAppIdentity? { nil }
    func runningBundleIdentifiers() -> Set<String> { lock.withLock { runningIDs } }
    func knownApplicationURLs() -> [URL] { lock.withLock { runningURLs } }
    func open(bundleID: String?, url: URL) {
        lock.withLock {
            runningIDs = bundleID.map { [$0] } ?? []
            runningURLs = [url]
        }
    }
}

private final class RecordingCleanerMutator: CleanerFileMutating, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [(CleanerDeletionMode, URL)] = []
    let trash: URL
    let afterRemoval: @Sendable () -> Void
    init(trash: URL, afterRemoval: @escaping @Sendable () -> Void = {}) {
        self.trash = trash
        self.afterRemoval = afterRemoval
    }
    var removedURLs: [URL] { lock.withLock { calls.map(\.1) } }
    var modes: [CleanerDeletionMode] { lock.withLock { calls.map(\.0) } }
    func moveToTrash(_ url: URL) throws -> URL {
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let destination = trash.appendingPathComponent(url.lastPathComponent)
        try FileManager.default.moveItem(at: url, to: destination)
        lock.withLock { calls.append((.trash, url)) }
        afterRemoval()
        return destination
    }
    func removePermanently(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
        lock.withLock { calls.append((.permanent, url)) }
        afterRemoval()
    }
    func restore(_ trashURL: URL, to originalURL: URL) throws {
        try FileManager.default.moveItem(at: trashURL, to: originalURL)
    }
}

private func liveCleanerRoot() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("cleaner-live-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func liveCandidate(_ url: URL, application: Bool = false, bundleID: String? = "test.live", appName: String? = "Live") throws -> CleanerCandidate {
    if application {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    } else {
        try Data("cache".utf8).write(to: url)
    }
    let fingerprint = try #require(CleanerFileInspection.fingerprint(at: url))
    return CleanerCandidate(
        url: url, category: application ? .application : .cache,
        associatedAppName: appName, associatedBundleID: bundleID,
        evidences: [], confidence: .high, status: .probableResidue, risk: .low,
        logicalSize: 5, applicationRunning: false, consequence: "synthetic test", selected: true,
        fingerprint: fingerprint
    )
}

@Test(arguments: [CleanerDeletionMode.trash, .permanent])
func cleaningRevalidatesApplicationOpenedAfterAnalysis(mode: CleanerDeletionMode) async throws {
    let root = try liveCleanerRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let identity = LiveCleanerIdentity()
    let candidate = try liveCandidate(root.appendingPathComponent("cache"))
    let mutator = RecordingCleanerMutator(trash: root.appendingPathComponent("Trash"))
    identity.open(bundleID: "test.live", url: root.appendingPathComponent("Live.app"))
    let output = try await CleanerExecutionService(
        coordinator: OperationCoordinator(), cleanerRepository: nil, history: nil,
        mutator: mutator, identityProvider: identity
    ).execute(plan: .init(candidates: [candidate]), mode: mode)
    #expect(output.summary.results.map(\.status) == [.permissionDenied])
    #expect(output.summary.results.first?.message == "Omitido: la aplicación está abierta. Ciérrala y vuelve a analizar.")
    #expect(output.summary.deletedLogicalBytes == 0)
    #expect(mutator.removedURLs.isEmpty)
    #expect(FileManager.default.fileExists(atPath: candidate.url.path))
}

@Test(arguments: [CleanerDeletionMode.trash, .permanent], [false, true])
func uninstallBlocksRunningApplicationAndAssociatedItems(mode: CleanerDeletionMode, withoutBundleID: Bool) async throws {
    let root = try liveCleanerRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let identity = LiveCleanerIdentity()
    let bundleID: String? = withoutBundleID ? nil : "test.live"
    let app = try liveCandidate(root.appendingPathComponent("Live.app"), application: true, bundleID: bundleID, appName: withoutBundleID ? nil : "Live")
    let cache = try liveCandidate(root.appendingPathComponent("cache"), bundleID: bundleID)
    // Canonical equality must also work through a symlink, including apps without ID.
    let alias = root.appendingPathComponent("Alias.app")
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: app.url)
    identity.open(bundleID: bundleID, url: alias)
    let mutator = RecordingCleanerMutator(trash: root.appendingPathComponent("Trash"))
    let output = try await CleanerExecutionService(
        coordinator: OperationCoordinator(), cleanerRepository: nil, history: nil,
        mutator: mutator, identityProvider: identity
    ).execute(plan: .init(candidates: [app, cache]), mode: mode, kind: "uninstall")
    #expect(output.summary.results.map(\.status) == [.permissionDenied, .unavailable])
    #expect(mutator.removedURLs.isEmpty)
    #expect(FileManager.default.fileExists(atPath: app.url.path))
    #expect(FileManager.default.fileExists(atPath: cache.url.path))
}

@Test(arguments: [CleanerDeletionMode.trash, .permanent], ["cleaning", "uninstall"])
func applicationOpeningMidExecutionPreservesPriorResults(mode: CleanerDeletionMode, kind: String) async throws {
    let root = try liveCleanerRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let identity = LiveCleanerIdentity()
    let first = try liveCandidate(root.appendingPathComponent("first"), bundleID: nil, appName: nil)
    let app = try liveCandidate(root.appendingPathComponent("Live.app"), application: true)
    let second = try liveCandidate(root.appendingPathComponent("second"))
    let third = try liveCandidate(root.appendingPathComponent("third"))
    let mutator = RecordingCleanerMutator(trash: root.appendingPathComponent("Trash")) {
        identity.open(bundleID: "test.live", url: app.url)
    }
    let candidates = kind == "uninstall" ? [first, app, second, third] : [first, second, third]
    let output = try await CleanerExecutionService(
        coordinator: OperationCoordinator(), cleanerRepository: nil, history: nil,
        mutator: mutator, identityProvider: identity
    ).execute(plan: .init(candidates: candidates), mode: mode, kind: kind)
    #expect(mutator.removedURLs == [first.url])
    #expect(mutator.modes == [mode])
    #expect(output.summary.results.map(\.status) == (kind == "uninstall"
        ? [.removed, .permissionDenied, .unavailable, .unavailable]
        : [.removed, .permissionDenied, .permissionDenied]))
    #expect(output.summary.removedCount == 1)
    #expect(output.summary.deletedLogicalBytes == 5)
    #expect(FileManager.default.fileExists(atPath: second.url.path))
    #expect(FileManager.default.fileExists(atPath: third.url.path))
}

@Test(arguments: [CleanerDeletionMode.trash, .permanent], ["cleaning", "uninstall"])
func closedApplicationStillAllowsRemoval(mode: CleanerDeletionMode, kind: String) async throws {
    let root = try liveCleanerRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let app = try liveCandidate(root.appendingPathComponent("Live.app"), application: true)
    let cache = try liveCandidate(root.appendingPathComponent("cache"))
    let mutator = RecordingCleanerMutator(trash: root.appendingPathComponent("Trash"))
    let output = try await CleanerExecutionService(
        coordinator: OperationCoordinator(), cleanerRepository: nil, history: nil,
        mutator: mutator, identityProvider: LiveCleanerIdentity()
    ).execute(plan: .init(candidates: [app, cache]), mode: mode, kind: kind)
    #expect(output.summary.results.map(\.status) == [.removed, .removed])
    #expect(mutator.removedURLs == [app.url, cache.url])
    #expect(mutator.modes == [mode, mode])
    #expect(output.summary.deletedLogicalBytes == 10)
}
