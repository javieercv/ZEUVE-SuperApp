import Foundation
import AppKit
import ZEUVECore
import ZEUVEStorage
import ZEUVEOperations
import CleanerModule

@MainActor
final class CleanerViewModel: ObservableObject {
    @Published var preferences: CleanerPreferences
    @Published var analysis: CleanerAnalysisResult?
    @Published var plan = CleanerRemovalPlan(candidates: [])
    @Published var uninstallAnalysis: CleanerUninstallAnalysis?
    @Published var isBusy = false
    @Published var errorMessage: String?
    @Published var resultMessage: String?
    @Published var executionSummary: CleanerExecutionSummary?
    @Published var lastHistoryID: UUID?
    @Published var spaceRoot: URL
    @Published var spaceTree: CleanerStorageNode?
    @Published var spaceEmptyMessage: String?
    @Published var spaceMinimumMB: Int = 0
    @Published var conservedPaths: [String] = []

    private let coordinator: OperationCoordinator
    private let repository: CleanerRepository?
    private let settingsStore: CleanerSettingsStore
    private let analysisService: CleanerAnalysisService
    private let executionService: CleanerExecutionService
    private let undoService: CleanerUndoService?
    private let identityProvider: SystemCleanerAppIdentityProvider
    private let storageScanner = CleanerStorageScanner()
    private let repositoryInitializationError: String?
    private var isShuttingDown = false
    private var spaceScanTask: Task<CleanerStorageNode?, Never>?
    private var backgroundCancellation: (@Sendable () -> Void)?

    init(coordinator: OperationCoordinator, storage: StorageContainer?) {
        self.coordinator = coordinator
        let repo: CleanerRepository?
        var repositoryInitializationError: String?
        if let storage {
            do { repo = try CleanerRepository(database: storage.database) }
            catch {
                repo = nil
                repositoryInitializationError = "No se pudo abrir la persistencia del Limpiador: \(error.localizedDescription)"
            }
        } else {
            repo = nil
            repositoryInitializationError = "La persistencia del Limpiador no está disponible."
        }
        self.repository = repo
        self.repositoryInitializationError = repositoryInitializationError
        self.settingsStore = CleanerSettingsStore(settings: storage?.settings)
        self.preferences = CleanerSettingsStore(settings: storage?.settings).load()
        self.identityProvider = SystemCleanerAppIdentityProvider()
        self.analysisService = CleanerAnalysisService(coordinator: coordinator, repository: repo)
        self.executionService = CleanerExecutionService(coordinator: coordinator, cleanerRepository: repo, history: storage?.history)
        if let repo, let history = storage?.history {
            self.undoService = CleanerUndoService(coordinator: coordinator, repository: repo, history: history)
        } else {
            self.undoService = nil
        }
        self.spaceRoot = FileManager.default.homeDirectoryForCurrentUser
        if let repo {
            do { self.conservedPaths = try repo.keptPaths().sorted() }
            catch {
                self.conservedPaths = []
                self.errorMessage = "No se pudieron cargar las decisiones «Conservar»: \(error.localizedDescription)"
            }
        } else {
            self.conservedPaths = []
            self.errorMessage = repositoryInitializationError
        }
    }

    func refreshUndoAvailability() async {
        guard !isBusy, let undoService else { return }
        do { lastHistoryID = try await undoService.latestRecoverableHistoryID() }
        catch OperationCoordinatorError.busy { }
        catch { errorMessage = "No se pudo comprobar Deshacer: \(error.localizedDescription)" }
    }

    var selectedCount: Int { plan.selectedCandidates.count }
    var selectedBytes: Int64 { plan.selectedLogicalBytes }
    var canUndoLast: Bool { lastHistoryID != nil && undoService != nil }

    func analyze(preservingResult: Bool = false) async {
        guard !isShuttingDown, !isBusy else { return }
        guard repository != nil else {
            errorMessage = repositoryInitializationError ?? "La persistencia del Limpiador no está disponible."
            return
        }
        isBusy = true; errorMessage = nil; uninstallAnalysis = nil
        if !preservingResult { resultMessage = nil; executionSummary = nil }
        defer { isBusy = false }
        do {
            let output = try await analysisService.analyze(preferences: preferences)
            analysis = output
            plan = CleanerPlanner.plan(candidates: output.candidates, selectSafeItems: !preservingResult && preferences.safeSelectionEnabled)
        } catch is CancellationError {
            resultMessage = "Análisis cancelado."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func cancel() { Task { await requestCancellation() } }
    private func requestCancellation() async {
        spaceScanTask?.cancel()
        backgroundCancellation?()
        if let current = await coordinator.current(), current.moduleID == cleanerModuleIdentifier {
            try? await coordinator.requestCancellation(id: current.id)
        }
    }

    func cancelAndWait() async {
        isShuttingDown = true
        await requestCancellation()
        _ = await spaceScanTask?.value
        // La suscripción entrega el estado actual al registrarse: no hay ventana entre
        // consultar current y esperar finish, aunque el consumidor omita progresos.
        for await snapshot in await coordinator.snapshots() {
            if snapshot?.moduleID != cleanerModuleIdentifier { break }
        }
        while isBusy {
            await requestCancellation()
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    func setSelected(_ selected: Bool, candidateID: UUID) {
        if uninstallAnalysis != nil {
            guard let candidate = plan.candidates.first(where: { $0.id == candidateID }) else { return }
            if selected && !canSelect(candidate) {
                resultMessage = "Selecciona primero la aplicación; sus elementos asociados solo pueden retirarse con ella."
                return
            }
            plan = CleanerPlanner.settingUninstallSelection(selected, candidateID: candidateID, in: plan)
        } else {
            plan = CleanerPlanner.settingSelection(selected, candidateID: candidateID, in: plan)
        }
    }

    func selectSafeItems() {
        if uninstallAnalysis != nil {
            let applicationSelected = plan.candidates.contains { $0.category == .application && $0.selected }
            plan = CleanerPlanner.selectingSafeUninstallItems(in: plan)
            if !applicationSelected { resultMessage = "Selecciona primero la aplicación para incluir sus elementos regenerables." }
        } else {
            plan = CleanerPlanner.plan(candidates: plan.candidates, selectSafeItems: true)
        }
    }

    func canSelect(_ candidate: CleanerCandidate) -> Bool {
        guard CleanerPlanner.canSelect(candidate) else { return false }
        if uninstallAnalysis != nil && candidate.category != .application {
            return plan.candidates.contains { $0.category == .application && $0.selected }
        }
        return true
    }

    func deselectAll() {
        plan = CleanerRemovalPlan(candidates: plan.candidates.map { CleanerPlanner.copy($0, selected: false) })
    }

    func conserve(_ candidate: CleanerCandidate, value: Bool = true) {
        guard let repository else { errorMessage = "No se pudo guardar la decisión de conservar."; return }
        do {
            try repository.keep(path: candidate.url.path, value: value)
            if value { plan = CleanerPlanner.markingKept(candidate.id, in: plan) }
            conservedPaths = (try repository.keptPaths()).sorted()
            resultMessage = value ? "Elemento marcado como Conservado." : "Se ha revocado la decisión de conservar."
        } catch { errorMessage = error.localizedDescription }
    }

    /// Medir el paquete y buscar sus elementos puede tardar: nunca en el hilo principal.
    func analyzeUninstall(_ application: CleanerAppInventoryItem, preservingResult: Bool = false) async {
        await analyzeUninstall(preservingResult: preservingResult) { application }
    }

    func analyzeDroppedApplication(_ url: URL) async {
        await analyzeUninstall(preservingResult: false) { try Self.inventoryItem(at: url) }
    }

    nonisolated private static func inventoryItem(at url: URL) throws -> CleanerAppInventoryItem {
        guard let identity = SystemCleanerAppIdentityProvider().identity(for: url) else { throw CleanerInvalidApplication() }
        let size = CleanerFileInspection.recursiveSize(at: url, shouldCancel: { Task.isCancelled }).logical
        try Task.checkCancellation()
        return CleanerAppInventoryItem(identity: identity, logicalSize: size)
    }

    private func analyzeUninstall(
        preservingResult: Bool, application: @escaping @Sendable () throws -> CleanerAppInventoryItem
    ) async {
        guard !isShuttingDown, !isBusy else { return }
        if !preservingResult { resultMessage = nil; executionSummary = nil }
        guard let repository else {
            errorMessage = repositoryInitializationError ?? "La persistencia del Limpiador no está disponible."
            uninstallAnalysis = nil
            plan = .init(candidates: [])
            return
        }
        isBusy = true
        defer { isBusy = false }
        let safeSelection = preferences.safeSelectionEnabled
        do {
            let output = try await runInBackground(name: "Analizando desinstalación") {
                let item = try application()
                let historical = try repository.loadInventory()
                let kept = try repository.keptPaths()
                let output = CleanerUninstallAnalyzer().analyze(
                    application: item, historicalApps: historical, keptPaths: kept, safeSelection: safeSelection
                )
                try Task.checkCancellation()
                return output
            }
            uninstallAnalysis = output
            plan = output.plan
        } catch is CancellationError {
            // Cancelar conserva lo que ya estaba en pantalla.
            if !preservingResult { resultMessage = "Análisis de la aplicación cancelado." }
        } catch let error as CleanerInvalidApplication {
            errorMessage = error.localizedDescription
        } catch {
            errorMessage = "No se pudo analizar la aplicación: \(error.localizedDescription)"
            uninstallAnalysis = nil
            plan = .init(candidates: [])
        }
    }

    /// Ejecuta trabajo de disco fuera del hilo principal, visible y cancelable en el coordinador.
    private func runInBackground<T: Sendable>(name: String, _ work: @escaping @Sendable () throws -> T) async throws -> T {
        let operationID = try await coordinator.begin(moduleID: cleanerModuleIdentifier, name: name)
        let task = Task.detached(priority: .userInitiated) { try work() }
        backgroundCancellation = { task.cancel() }
        let result = await task.result
        backgroundCancellation = nil
        let cancelled = await coordinator.shouldCancel(id: operationID)
        try? await coordinator.finish(id: operationID)
        if cancelled || isShuttingDown { throw CancellationError() }
        return try result.get()
    }

    func closeApplicationAndReanalyze() {
        guard let uninstallAnalysis, let bundleID = uninstallAnalysis.application.identity.bundleID else { return }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == bundleID }
        apps.forEach { _ = $0.terminate() }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            // Si mientras tanto se eligió otra cosa, este resultado ya no corresponde.
            guard self.uninstallAnalysis?.application.id == uninstallAnalysis.application.id else { return }
            await self.analyzeUninstall(uninstallAnalysis.application)
        }
    }

    func executeCurrentPlan(kind: String? = nil) async {
        guard !isShuttingDown, !isBusy, !plan.selectedCandidates.isEmpty else { return }
        guard repository != nil else {
            errorMessage = repositoryInitializationError ?? "La persistencia del Limpiador no está disponible."
            return
        }
        let applicationURL = uninstallAnalysis.map { URL(fileURLWithPath: $0.application.identity.path) }
        let shouldRefresh = uninstallAnalysis == nil
        isBusy = true; errorMessage = nil; resultMessage = nil
        do {
            let output = try await executionService.execute(plan: plan, mode: preferences.deletionMode, kind: kind ?? (shouldRefresh ? "cleaning" : "uninstall"))
            let summary = output.summary
            if output.undoAvailable && undoService != nil { lastHistoryID = output.historyID }
            executionSummary = summary
            resultMessage = "\(summary.outcome.statusText(succeededWord: ("retirado", "retirados"))). \(CleanerExecutionSummary.text(summary.outcome))."
            if let warning = output.historyWarning { resultMessage = "\(resultMessage ?? "") \(warning)" }
            plan = CleanerRemovalPlan(candidates: [])
            analysis = nil
            uninstallAnalysis = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isBusy = false
        await refreshUndoAvailability()
        guard errorMessage == nil else { return }
        if let applicationURL, FileManager.default.fileExists(atPath: applicationURL.path) {
            await analyzeUninstall(preservingResult: true) { try Self.inventoryItem(at: applicationURL) }
            deselectAll()
        } else {
            await analyze(preservingResult: true)
        }
    }

    func undoLast() async {
        guard !isShuttingDown, let historyID = lastHistoryID, let undoService else { return }
        isBusy = true; defer { isBusy = false }
        do {
            let output = try await undoService.undo(historyID: historyID)
            let summary = output.summary
            let missed = summary.skippedCount + summary.failedCount
            resultMessage = summary.unprocessedCount > 0
                ? "Restauración detenida: \(SpanishCount.text(summary.restoredCount, "restaurado", "restaurados")), \(summary.unprocessedCount) sin procesar. Pulsa Deshacer para continuar."
                : "\(SpanishCount.text(summary.restoredCount, "elemento restaurado", "elementos restaurados")); sin restaurar: \(missed)."
            if summary.unprocessedCount > 0, missed > 0 { resultMessage = "\(resultMessage ?? "") \(missed) no se pudieron restaurar." }
            if let warning = output.historyWarning { resultMessage = "\(resultMessage ?? "") \(warning)" }
            executionSummary = nil
            lastHistoryID = try await undoService.latestRecoverableHistoryID()
        } catch { errorMessage = error.localizedDescription }
    }

    func persistPreferences() {
        preferences.oldInstallerDays = max(1, preferences.oldInstallerDays)
        do { try settingsStore.save(preferences) } catch { errorMessage = error.localizedDescription }
    }

    func restorePreferences() {
        preferences = .default
        do { try settingsStore.restoreDefaults() } catch { errorMessage = error.localizedDescription }
    }

    func restorePersistentDefaultsForGlobalReset() -> [String] {
        preferences = .default
        do { try settingsStore.restoreDefaults(); return [] }
        catch { return ["Limpiador: \(error.localizedDescription)"] }
    }

    func addAdditionalLocation(_ url: URL) {
        do {
            let bookmark = try SystemFolderBookmarkCodec().makeBookmark(for: url)
            guard !preferences.additionalFolderBookmarks.contains(bookmark) else { return }
            preferences.additionalFolderBookmarks.append(bookmark)
            persistPreferences()
        } catch { errorMessage = error.localizedDescription }
    }

    func removeAdditionalLocation(at index: Int) {
        guard preferences.additionalFolderBookmarks.indices.contains(index) else { return }
        preferences.additionalFolderBookmarks.remove(at: index); persistPreferences()
    }

    func additionalLocationNames() -> [String] {
        let codec = SystemFolderBookmarkCodec()
        return preferences.additionalFolderBookmarks.map { data in
            (try? codec.resolveBookmark(data).url.path) ?? "Ubicación no disponible"
        }
    }

    func revokeConservedPath(_ path: String) {
        guard let repository else {
            errorMessage = repositoryInitializationError ?? "La persistencia del Limpiador no está disponible."
            return
        }
        do { try repository.keep(path: path, value: false); conservedPaths = try repository.keptPaths().sorted() }
        catch { errorMessage = error.localizedDescription }
    }

    func locateApplication(for candidate: CleanerCandidate, at url: URL) async {
        guard !isShuttingDown, !isBusy else { return }
        guard let identity = identityProvider.identity(for: url) else { errorMessage = "La ruta seleccionada no contiene una aplicación válida."; return }
        if let expected = candidate.associatedBundleID, identity.bundleID != expected {
            errorMessage = "La aplicación seleccionada no coincide con el Bundle ID esperado (\(expected))."; return
        }
        isBusy = true
        do {
            let repository = self.repository
            try await runInBackground(name: "Comprobando la aplicación") {
                try repository?.upsertInventory([try Self.inventoryItem(at: url)])
            }
            isBusy = false
            await analyze()
            if errorMessage == nil { resultMessage = "Ubicación de la aplicación actualizada." }
        } catch is CancellationError {
            isBusy = false
            resultMessage = "Comprobación cancelada."
        } catch {
            isBusy = false
            errorMessage = error.localizedDescription
        }
    }

    func clearInventoryHistory() {
        do { try repository?.clearInventoryHistory(); resultMessage = "Inventario histórico del Limpiador borrado." }
        catch { errorMessage = error.localizedDescription }
    }

    func scanSpace(root: URL? = nil) async {
        guard !isShuttingDown, !isBusy else { return }
        let target = root ?? spaceRoot
        isBusy = true; errorMessage = nil
        do {
            let operationID = try await coordinator.begin(moduleID: cleanerModuleIdentifier, name: "Analizando espacio")
            do {
                try? await coordinator.update(id: operationID, progress: .init(completed: 0, total: nil, phase: "Calculando tamaños", currentItem: target.lastPathComponent))
                let minimum = Int64(max(0, spaceMinimumMB)) * 1_024 * 1_024
                let scanner = storageScanner
                let task = Task.detached { scanner.scan(root: target, maximumDepth: 3) }
                spaceScanTask = task
                let node = await task.value
                spaceScanTask = nil
                if await coordinator.shouldCancel(id: operationID) {
                    resultMessage = "Análisis de espacio cancelado."
                } else if let node {
                    spaceTree = minimum > 0 ? Self.filter(node: node, minimum: minimum) : node
                    spaceEmptyMessage = spaceTree == nil ? "Ningún elemento de esta carpeta supera el tamaño mínimo elegido. Reduce el mínimo y vuelve a analizar." : nil
                } else {
                    spaceTree = nil
                    spaceEmptyMessage = "No se pudo analizar esta carpeta. Comprueba que sigue disponible y que ZEUVE tiene acceso."
                }
                spaceRoot = target
                try? await coordinator.finish(id: operationID)
            } catch {
                try? await coordinator.finish(id: operationID)
                throw error
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        spaceScanTask = nil
        isBusy = false
    }

    private static func filter(node: CleanerStorageNode, minimum: Int64) -> CleanerStorageNode? {
        let children = node.children.compactMap { filter(node: $0, minimum: minimum) }
        guard node.logicalSize >= minimum || !children.isEmpty else { return nil }
        return CleanerStorageNode(url: node.url, logicalSize: node.logicalSize, allocatedSize: node.allocatedSize, isDirectory: node.isDirectory, children: children)
    }
}

private struct CleanerInvalidApplication: LocalizedError {
    var errorDescription: String? { "El elemento soltado no es un bundle .app válido." }
}
