import Foundation
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ZEUVECore
import ZEUVEStorage
import ZEUVEOperations
import OrganizerModule

@MainActor
enum OrganizerUIState: Equatable {
    case idle
    case planning
    case ready
    case executing
    case cancelling
    case undoing

    var isBusy: Bool {
        switch self {
        case .planning, .executing, .cancelling, .undoing: return true
        case .idle, .ready: return false
        }
    }
}

/// Archivo que ha quedado pendiente y motivo, para poder consultarlos todos.
struct OrganizerIssue: Identifiable, Sendable, Equatable {
    let id: Int
    let name: String
    let location: String
    let reason: String

    static func list(from files: [OrganizerRecoveryFile]) -> [Self] {
        files.filter { $0.state != .inSource }.enumerated().map { index, file in
            Self(id: index, name: file.item.source.lastPathComponent,
                 location: file.state == .conflict || file.state == .restorable || file.state == .modified
                    ? file.item.destination.path : file.item.source.path,
                 reason: file.state.explanation)
        }
    }

    static func list(from payload: OrganizerHistoryPayload) -> [Self] {
        guard let items = payload.undoItems else {
            return payload.undoDetails.enumerated().map { Self(id: $0, name: $1, location: "", reason: "") }
        }
        return list(from: items)
    }

    static func list(from items: [OrganizerRestorationItem]) -> [Self] {
        items.filter { $0.outcome != .restored && $0.outcome != .alreadyInSource }.enumerated().map { index, item in
            Self(id: index, name: item.source.lastPathComponent, location: item.destination.path, reason: item.outcome.explanation)
        }
    }
}

struct OrganizerIssueList: Identifiable {
    let id = UUID()
    let title: String
    let issues: [OrganizerIssue]
}

extension OrganizerFileState {
    var explanation: String {
        switch self {
        case .inSource: return "Está en su sitio original."
        case .restorable: return "Se movió y puede volver a su sitio."
        case .conflict: return "Ya hay otro archivo en su sitio original."
        case .missing: return "No aparece ni en el origen ni en el destino."
        case .volumeUnavailable: return "El disco no está conectado."
        case .permissionDenied: return "Faltan permisos para moverlo."
        case .uncertainIdentity: return "No es seguro que sea el mismo archivo."
        case .modified: return "Ha cambiado después de moverse."
        }
    }
}

extension OrganizerRestorationOutcome {
    var explanation: String {
        switch self {
        case .restored: return "Restaurado."
        case .alreadyInSource: return "Ya estaba en su sitio."
        case .retryableConflict: return "Ya hay otro archivo en su sitio original. Muévelo o cámbiale el nombre y reintenta."
        case .modified: return "Ha cambiado después de organizarse. No se mueve."
        case .missing: return "Ya no está donde se dejó."
        case .volumeUnavailable: return "El disco no está conectado. Conéctalo y reintenta."
        case .permissionDenied: return "Faltan permisos para moverlo. Corrígelos y reintenta."
        }
    }
}

extension OrganizerRecoveryEntry {
    var headline: String {
        var parts = ["\(ZEUVEPlural.files(moved)) por devolver", "\(inSource) en su sitio"]
        if conflicts > 0 { parts.append(conflicts == 1 ? "1 conflicto" : "\(conflicts) conflictos") }
        if unverifiable > 0 { parts.append("\(unverifiable) por revisar") }
        return parts.joined(separator: " · ")
    }
}

enum ZEUVEPlural {
    static func files(_ count: Int) -> String { SpanishCount.files(count) }
    static func operations(_ count: Int) -> String { SpanishCount.operations(count) }
}

struct OrganizerCompletion: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let folder: URL?
    let moved: Int?
    let foldersCreated: Int?
    let renamed: Int?
    let undoRecordID: UUID?
    let issues: [OrganizerIssue]

    init(
        title: String,
        message: String,
        folder: URL?,
        moved: Int? = nil,
        foldersCreated: Int? = nil,
        renamed: Int? = nil,
        undoRecordID: UUID? = nil,
        issues: [OrganizerIssue] = []
    ) {
        self.issues = issues
        self.title = title
        self.message = message
        self.folder = folder
        self.moved = moved
        self.foldersCreated = foldersCreated
        self.renamed = renamed
        self.undoRecordID = undoRecordID
    }
}

@MainActor
final class OrganizerViewModel: ObservableObject {
    @Published var folderURL: URL?
    @Published var options = OrganizerOptions()
    @Published var defaultOptions = OrganizerOptions()
    @Published var plan: OrganizerPlan? { didSet { rebuildPlanPresentation() } }
    @Published var selectedIDs = Set<UUID>() { didSet { rebuildSummary() } }
    @Published var searchText = "" { didSet { rebuildFilteredOperations() } }
    @Published private(set) var planSummary: OrganizerPlanSummary?
    @Published private(set) var selectionGroups: [OrganizerSelectionGroup] = []
    @Published private(set) var filteredOperations: [OrganizerMoveOperation] = []
    private var summaryTask: Task<Void, Never>?
    private var groupsTask: Task<Void, Never>?
    private var filterTask: Task<Void, Never>?
    private(set) var shutdownWarning: String?
    private var isShuttingDown = false
    private let workerServices: OrganizerWorkerServices
    @Published var progress: OperationProgress?
    @Published var state: OrganizerUIState = .idle
    @Published var errorMessage: String?
    @Published var warningMessage: String?
    @Published var completion: OrganizerCompletion?
    @Published private(set) var pendingRecoveries: [OrganizerRecoveryEntry] = []
    @Published var recoveryPrompt: OrganizerRecoveryEntry?
    @Published var reviewedRecovery: OrganizerRecoveryEntry?
    @Published var issueList: OrganizerIssueList?
    /// Cambia cuando el historial guardado ya no coincide con lo que muestran las vistas.
    @Published private(set) var historyRevision = 0
    @Published var recentFolders: [URL] = []

    let unavailableMessage: String?

    private let coordinator: OperationCoordinator?
    private let settings: SettingsRepository?
    private let history: OrganizerHistoryService?
    private let logger: LocalLogger?
    private var currentOperationID: UUID?
    @Published private var operationTask: Task<Void, Never>?
    private var planningWorker: Task<OrganizerPlan, Error>?
    private var executionWorker: Task<OrganizerExecutionReceipt, Error>?
    private var undoWorker: Task<(OrganizerUndoResult, URL?), Error>?

    init(
        coordinator: OperationCoordinator,
        settings: SettingsRepository,
        history: OrganizerHistoryService,
        logger: LocalLogger? = nil,
        fileManager: FileManager = .default
    ) {
        self.workerServices = OrganizerWorkerServices(fileManager: fileManager)
        self.coordinator = coordinator
        self.settings = settings
        self.history = history
        self.logger = logger
        self.unavailableMessage = nil
        let savedDefaults = (try? settings.value(forKey: OrganizerStorageKeys.defaultOptions, as: OrganizerOptions.self))
            ?? (try? settings.value(forKey: OrganizerStorageKeys.Legacy.options, as: OrganizerOptions.self))
        if let savedDefaults {
            defaultOptions = savedDefaults
            options = savedDefaults
        }
        if let recent = try? settings.value(forKey: OrganizerStorageKeys.lastFolder, as: String.self) {
            folderURL = URL(fileURLWithPath: recent, isDirectory: true)
        }
        let recentPaths = (try? settings.value(forKey: OrganizerStorageKeys.recentFolders, as: [String].self)) ?? []
        recentFolders = recentPaths.map { URL(fileURLWithPath: $0, isDirectory: true) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private init(unavailableMessage: String) {
        self.workerServices = OrganizerWorkerServices(fileManager: .default)
        self.coordinator = nil
        self.settings = nil
        self.history = nil
        self.logger = nil
        self.unavailableMessage = unavailableMessage
    }

    static func unavailable(message: String) -> OrganizerViewModel {
        OrganizerViewModel(unavailableMessage: message)
    }


    var selectedCount: Int { selectedIDs.count }
    var canPlan: Bool { folderURL != nil && !isShuttingDown && !state.isBusy && operationTask == nil && unavailableMessage == nil }
    var canExecute: Bool { plan != nil && !selectedIDs.isEmpty && !isShuttingDown && !state.isBusy && operationTask == nil && unavailableMessage == nil }

    private func rebuildPlanPresentation() {
        if plan == nil && !searchText.isEmpty { searchText = "" }
        groupsTask?.cancel()
        selectionGroups = []
        if let plan {
            groupsTask = Task { [weak self] in
                let groups = await Task.detached(priority: .userInitiated) {
                    OrganizerSelectionGroup.build(plan.operations)
                }.value
                guard !Task.isCancelled else { return }
                self?.selectionGroups = groups
            }
        }
        rebuildSummary()
        rebuildFilteredOperations()
    }

    private func rebuildSummary() {
        summaryTask?.cancel()
        guard let plan else { planSummary = nil; return }
        let selection = selectedIDs
        summaryTask = Task { [weak self] in
            let summary = await Task.detached(priority: .userInitiated) {
                plan.summary(selectedIDs: selection)
            }.value
            guard !Task.isCancelled else { return }
            self?.planSummary = summary
        }
    }

    private func rebuildFilteredOperations() {
        filterTask?.cancel()
        guard let plan else { filteredOperations = []; return }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if query.isEmpty { filteredOperations = plan.operations; return }
        filterTask = Task { [weak self] in
            let operations = await Task.detached(priority: .userInitiated) {
                plan.operations.filter {
                    $0.source.lastPathComponent.lowercased().contains(query)
                        || String($0.destination.path.dropFirst(plan.baseFolder.path.count + 1)).lowercased().contains(query)
                        || $0.category.lowercased().contains(query)
                        || $0.formatFolder.lowercased().contains(query)
                }
            }.value
            guard !Task.isCancelled else { return }
            self?.filteredOperations = operations
        }
    }

    func persistDefaultOptions() {
        guard let settings else { return }
        do {
            try settings.set(defaultOptions, forKey: OrganizerStorageKeys.defaultOptions)
        } catch {
            errorMessage = "No se han podido guardar los valores predeterminados del Organizador: \(error.localizedDescription)"
        }
    }

    func restoreDefaultOptions() {
        defaultOptions = OrganizerOptions()
        persistDefaultOptions()
    }

    func saveCustomRule(extensionName: String, category: String, formatFolder: String) -> Bool {
        do {
            let value = try OrganizerExtensionRules.normalizedRule(extension: extensionName, category: category, formatFolder: formatFolder)
            defaultOptions.customRules[value.extensionName] = value.rule
            persistDefaultOptions()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func removeCustomRule(_ extensionName: String) {
        defaultOptions.customRules.removeValue(forKey: extensionName)
        persistDefaultOptions()
    }

    func applyDefaultOptionsToCurrentOperation() {
        guard !state.isBusy else { return }
        options = defaultOptions
        clearPlan()
    }

    func clearRecentFolders() {
        recentFolders = []
        guard let settings else { return }
        do {
            try settings.set([String](), forKey: OrganizerStorageKeys.recentFolders)
            try settings.removeValue(forKey: OrganizerStorageKeys.lastFolder)
        } catch {
            errorMessage = "Se ha vaciado la lista durante esta sesión, pero no se ha podido guardar el cambio: \(error.localizedDescription)"
        }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Selecciona la carpeta que quieres organizar"
        panel.prompt = "Seleccionar"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            setFolder(url)
        }
    }

    func setFolder(_ url: URL) {
        folderURL = url.standardizedFileURL
        options = defaultOptions
        plan = nil
        selectedIDs.removeAll()
        state = .idle
        let normalized = url.standardizedFileURL
        recentFolders.removeAll { $0.standardizedFileURL.path == normalized.path }
        recentFolders.insert(normalized, at: 0)
        recentFolders = Array(recentFolders.prefix(5))
        if let settings {
            do {
                try settings.set(normalized.path, forKey: OrganizerStorageKeys.lastFolder)
                try settings.set(recentFolders.map(\.path), forKey: OrganizerStorageKeys.recentFolders)
            } catch {
                errorMessage = "La carpeta se ha seleccionado, pero no se ha podido guardar en recientes: \(error.localizedDescription)"
            }
        }
    }

    func clearPlan() {
        plan = nil
        selectedIDs.removeAll()
        progress = nil
        state = .idle
    }

    func selectAll() {
        selectedIDs = Set(plan?.operations.map(\.id) ?? [])
    }

    func selectNone() {
        selectedIDs.removeAll()
    }

    func toggle(_ operation: OrganizerMoveOperation) {
        setSelected([operation.id], selected: !selectedIDs.contains(operation.id))
    }

    func setSelected(_ ids: Set<UUID>, selected: Bool) {
        if selected {
            selectedIDs.formUnion(ids)
        } else {
            selectedIDs.subtract(ids)
        }
    }

    func analyze() {
        guard canPlan, let folderURL, let coordinator else { return }
        state = .planning
        operationTask?.cancel()
        operationTask = Task { [weak self] in
            guard let self else { return }
            defer { operationTask = nil }
            do {
                state = .planning
                progress = OperationProgress(completed: 0, total: nil, phase: "Preparando análisis")
                _ = try? await logger?.write(
                    .info,
                    category: "organizador",
                    message: "Inicio del análisis",
                    metadata: [:]
                )
                let operationID = try await coordinator.begin(
                    moduleID: organizerModuleIdentifier,
                    name: "Analizando carpeta"
                )
                currentOperationID = operationID
                try Task.checkCancellation()
                let pair = AsyncStream<OperationProgress>.makeStream(bufferingPolicy: .bufferingNewest(1))
                let services = workerServices
                let optionsSnapshot = options
                let worker = Task.detached(priority: .userInitiated) {
                    let coalescer = LatestValueCoalescer<OperationProgress> { pair.continuation.yield($0) }
                    defer {
                        coalescer.flush()
                        coalescer.cancel()
                        pair.continuation.finish()
                    }
                    return try services.planner.buildPlan(
                        folder: folderURL,
                        options: optionsSnapshot,
                        progress: { coalescer.submit($0) }
                    )
                }
                planningWorker = worker
                let progressTask = Task { [weak self] in
                    for await update in pair.stream {
                        guard let self, currentOperationID == operationID else { return }
                        progress = update
                        try? await coordinator.update(id: operationID, progress: update)
                    }
                }
                let outcome = await worker.result
                await progressTask.value
                let newPlan = try outcome.get()
                try await coordinator.finish(id: operationID)
                currentOperationID = nil
                planningWorker = nil
                plan = newPlan
                selectedIDs = Set(newPlan.operations.map(\.id))
                progress = nil
                state = .ready
                _ = try? await logger?.write(
                    .info,
                    category: "organizador",
                    message: "Análisis completado",
                    metadata: ["operaciones": "\(newPlan.operations.count)", "omitidos": "\(newPlan.ignored.count)"]
                )
            } catch is CancellationError {
                await finishCancelledOperation(coordinator)
            } catch {
                await finishFailedOperation(coordinator, error: error)
            }
        }
    }

    func execute() {
        guard canExecute, let plan, !selectedIDs.isEmpty, let coordinator, let history else { return }
        state = .executing
        shutdownWarning = nil
        warningMessage = nil
        let selected = selectedIDs
        let startedAt = Date()
        operationTask?.cancel()
        operationTask = Task { [weak self] in
            guard let self else { return }
            defer { operationTask = nil }
            do {
                state = .executing
                progress = OperationProgress(completed: 0, total: selected.count, phase: "Preparando organización")
                let operationID = try await coordinator.begin(
                    moduleID: organizerModuleIdentifier,
                    name: "Organizando archivos"
                )
                currentOperationID = operationID
                try Task.checkCancellation()
                let pair = AsyncStream<OperationProgress>.makeStream(bufferingPolicy: .bufferingNewest(1))
                let services = workerServices
                let worker = Task.detached(priority: .userInitiated) {
                    let coalescer = LatestValueCoalescer<OperationProgress> { pair.continuation.yield($0) }
                    defer {
                        coalescer.flush()
                        coalescer.cancel()
                        pair.continuation.finish()
                    }
                    return try history.execute(
                        plan: plan,
                        selectedIDs: selected,
                        operationID: operationID,
                        fileManager: services.fileManager,
                        progress: { coalescer.submit($0) }
                    )
                }
                executionWorker = worker
                let progressTask = Task { [weak self] in
                    for await update in pair.stream {
                        guard let self, currentOperationID == operationID else { return }
                        progress = update
                        try? await coordinator.update(id: operationID, progress: update)
                    }
                }
                let outcome = await worker.result
                await progressTask.value
                let receipt = try outcome.get()
                let result = receipt.execution
                executionWorker = nil
                let savedRecordID: UUID?
                do {
                    if let error = receipt.historyError { throw error }
                    savedRecordID = result.operationID
                } catch {
                    savedRecordID = nil
                    let failure = ZEUVEHistoryPersistence.attempt { throw error }
                    warningMessage = failure?.warning
                    _ = try? await logger?.write(
                        .warning,
                        category: "organizador",
                        message: "No se ha podido guardar el historial",
                        metadata: failure?.logMetadata ?? [:]
                    )
                }
                try await coordinator.finish(id: operationID)
                currentOperationID = nil
                self.plan = nil
                selectedIDs.removeAll()
                progress = nil
                state = .idle
                historyRevision += 1
                if savedRecordID == nil {
                    await loadRecoveries()
                    warningMessage = (warningMessage.map { $0 + "\n\n" } ?? "")
                        + "Los movimientos se conservan en el diario de recuperación. Puedes devolverlos o pasarlos al Historial desde el aviso del Organizador."
                }
                _ = try? await logger?.write(
                    .info,
                    category: "organizador",
                    message: "Organización completada",
                    metadata: ["movidos": "\(result.moved)", "omitidos": "\(result.skipped)", "renombrados": "\(result.renamed)"]
                )
                completion = OrganizerCompletion(
                    title: "Organización completada",
                    message: "\(result.moved == 1 ? "Se ha organizado 1 archivo" : "Se han organizado \(result.moved.formatted()) archivos").\(result.skipped == 0 ? "" : result.skipped == 1 ? " Se omitió 1." : " Se omitieron \(result.skipped.formatted()).")",
                    folder: result.baseFolder,
                    moved: result.moved,
                    foldersCreated: result.createdDirectories.count,
                    renamed: result.renamed,
                    undoRecordID: savedRecordID
                )
            } catch is CancellationError {
                await recordInterruption(plan: plan, selected: selected.count, startedAt: startedAt, error: nil)
                await finishCancelledOperation(coordinator)
            } catch {
                await recordInterruption(plan: plan, selected: selected.count, startedAt: startedAt, error: error)
                await finishFailedOperation(coordinator, error: error)
            }
        }
    }

    func cancel() {
        guard state.isBusy, state != .undoing, undoWorker == nil else { return }
        state = .cancelling
        planningWorker?.cancel()
        executionWorker?.cancel()
        operationTask?.cancel()
        if let coordinator, let currentOperationID {
            Task { try? await coordinator.requestCancellation(id: currentOperationID) }
        }
    }

    func cancelAndWait() async {
        isShuttingDown = true
        let task = operationTask
        // Deshacer no es cancelable. La tarea abarca también el historial y la marcha atrás.
        cancel()
        await task?.value
    }

    func exportPlan() {
        guard let plan else { return }
        let panel = NSSavePanel()
        panel.title = "Exportar planificación"
        panel.nameFieldStringValue = "plan-organizacion.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try OrganizerCSVExporter().export(plan: plan, to: url, selectedIDs: selectedIDs)
                completion = OrganizerCompletion(
                    title: "Plan exportado",
                    message: "La planificación se ha guardado correctamente.",
                    folder: url.deletingLastPathComponent()
                )
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Solo consulta: abrir ZEUVE nunca mueve archivos.
    func loadRecoveries(prompt: Bool = false) async {
        guard let history, let coordinator, !isShuttingDown else { return }
        do {
            let service = OrganizerRecoveryService(journal: try history.journalRepository(), coordinator: coordinator)
            let entries = try await Task.detached(priority: .utility) { try service.abandonedOperations() }.value
            guard !isShuttingDown else { return }
            pendingRecoveries = entries
            if prompt { recoveryPrompt = entries.first }
        } catch {
            _ = try? await logger?.write(.warning, category: "organizador", message: "No se ha podido leer el diario de recuperación",
                                         metadata: ["tipo": String(reflecting: type(of: error))])
            if prompt { warningMessage = "No se ha podido comprobar si quedó alguna organización a medias." }
        }
    }

    /// Vuelve a mirar el disco: un conflicto puede haberse resuelto fuera de ZEUVE.
    func reviewRecovery(_ entry: OrganizerRecoveryEntry) async {
        await loadRecoveries()
        reviewedRecovery = pendingRecoveries.first { $0.id == entry.id }
    }

    func recover(_ entry: OrganizerRecoveryEntry) {
        runRecovery(phase: "Recuperando organización") { service, report in
            let result = try await service.restore(operationID: entry.id, progress: report)
            let issues = OrganizerIssue.list(from: result.files)
            return OrganizerCompletion(
                title: result.closed ? "Archivos restaurados" : "Quedan archivos por resolver",
                message: "\(ZEUVEPlural.files(result.restored + result.alreadyInSource)) en su sitio original."
                    + (result.closed ? "" : " \(ZEUVEPlural.files(issues.count)) sin mover. El aviso seguirá en el Organizador."),
                folder: entry.baseFolder,
                issues: issues
            )
        }
    }

    func keepRecovery(_ entry: OrganizerRecoveryEntry) {
        runRecovery(phase: "Guardando en el historial") { service, _ in
            let record = try await service.keepAsIs(operationID: entry.id)
            return OrganizerCompletion(
                title: "Archivos conservados",
                message: "No se ha movido nada. La operación está en el Historial.",
                folder: entry.baseFolder,
                undoRecordID: record.undoAvailable ? record.id : nil
            )
        }
    }

    private func runRecovery(
        phase: String,
        _ body: @escaping @Sendable (OrganizerRecoveryService, @escaping OrganizerProgressHandler) async throws -> OrganizerCompletion
    ) {
        recoveryPrompt = nil
        reviewedRecovery = nil
        guard !isShuttingDown, !state.isBusy, operationTask == nil, let coordinator, let history else { return }
        // Como Deshacer, no se cancela: al salir se espera a que termine.
        state = .undoing
        progress = OperationProgress(completed: 0, total: nil, phase: phase)
        operationTask = Task { [weak self] in
            guard let self else { return }
            defer { operationTask = nil }
            let pair = AsyncStream<OperationProgress>.makeStream(bufferingPolicy: .bufferingNewest(1))
            let coalescer = LatestValueCoalescer<OperationProgress> { pair.continuation.yield($0) }
            let progressTask = Task { [weak self] in
                for await update in pair.stream { self?.progress = update }
            }
            let outcome: Result<OrganizerCompletion, Error>
            do {
                let service = OrganizerRecoveryService(journal: try history.journalRepository(), coordinator: coordinator)
                outcome = .success(try await body(service, { coalescer.submit($0) }))
            } catch { outcome = .failure(error) }
            coalescer.flush()
            coalescer.cancel()
            pair.continuation.finish()
            await progressTask.value
            progress = nil
            state = plan == nil ? .idle : .ready
            historyRevision += 1
            await loadRecoveries()
            switch outcome {
            case .success(let value):
                completion = value
                if isShuttingDown, !value.issues.isEmpty { shutdownWarning = value.message }
            case .failure(let error): await finishFailedOperation(coordinator, error: error)
            }
        }
    }

    func undo(recordID: UUID) {
        guard !isShuttingDown, !state.isBusy, operationTask == nil, let coordinator, let history else { return }
        state = .undoing
        operationTask = Task { [weak self] in
            guard let self else { return }
            defer { operationTask = nil }
            do {
                progress = OperationProgress(completed: 0, total: nil, phase: "Deshaciendo organización")
                let operationID = try await coordinator.begin(
                    moduleID: organizerModuleIdentifier,
                    name: "Deshaciendo organización"
                )
                currentOperationID = operationID
                let pair = AsyncStream<OperationProgress>.makeStream(bufferingPolicy: .bufferingNewest(1))
                let worker = Task.detached(priority: .userInitiated) {
                    let coalescer = LatestValueCoalescer<OperationProgress> { pair.continuation.yield($0) }
                    defer {
                        coalescer.flush()
                        coalescer.cancel()
                        pair.continuation.finish()
                    }
                    let result = try history.undo(recordID: recordID, progress: { coalescer.submit($0) })
                    return (result, try? history.detail(recordID: recordID).execution.baseFolder)
                }
                undoWorker = worker
                let progressTask = Task { [weak self] in
                    for await update in pair.stream {
                        guard let self, currentOperationID == operationID else { return }
                        progress = update
                        try? await coordinator.update(id: operationID, progress: update)
                    }
                }
                let outcome = await worker.result
                await progressTask.value
                let (result, folder) = try outcome.get()
                try await coordinator.finish(id: operationID)
                currentOperationID = nil
                undoWorker = nil
                state = plan == nil ? .idle : .ready
                progress = nil
                _ = try? await logger?.write(
                    result.status == .undone ? .info : .warning,
                    category: "organizador",
                    message: result.status == .undone ? "Organización deshecha" : "Deshacer incompleto",
                    metadata: ["restaurados": "\(result.restored)", "omitidos": "\(result.skipped)"]
                )
                if isShuttingDown, result.skipped > 0 {
                    shutdownWarning = "Deshacer no ha podido restaurar \(ZEUVEPlural.files(result.skipped)).\n"
                        + result.details.prefix(5).joined(separator: "\n")
                        + "\nPuedes consultarlos todos desde el Historial."
                }
                completion = OrganizerCompletion(
                    title: result.status == .undone ? "Organización deshecha" : "Deshacer incompleto",
                    message: result.status == .undone
                        ? "\(ZEUVEPlural.files(result.restored)) de vuelta en su sitio."
                        : "\(ZEUVEPlural.files(result.restored)) de vuelta en su sitio y \(ZEUVEPlural.files(result.skipped)) sin restaurar."
                            + (result.undoAvailable ? " Puedes resolver los conflictos y reintentar." : ""),
                    folder: folder,
                    undoRecordID: result.undoAvailable ? recordID : nil,
                    issues: OrganizerIssue.list(from: result.items)
                )
                historyRevision += 1
            } catch is CancellationError {
                await finishCancelledOperation(coordinator)
            } catch {
                historyRevision += 1
                await finishFailedOperation(coordinator, error: error)
            }
        }
    }

    func undoCompletion(recordID: UUID) {
        completion = nil
        undo(recordID: recordID)
    }

    func showIssues(recordID: UUID) {
        guard let history else { return }
        Task { [weak self] in
            do {
                let issues = try await Task.detached { OrganizerIssue.list(from: try history.detail(recordID: recordID)) }.value
                self?.issueList = OrganizerIssueList(title: "Archivos sin restaurar", issues: issues)
            } catch { self?.errorMessage = error.localizedDescription }
        }
    }

    /// Historiales antiguos bloqueados: se comprueban uno a uno y solo a petición.
    func revalidateUndo(recordID: UUID) {
        guard let history, !state.isBusy else { return }
        Task { [weak self] in
            do {
                let available = try await Task.detached { try history.revalidateUndo(recordID: recordID) }.value
                self?.historyRevision += 1
                self?.warningMessage = available
                    ? "Quedan archivos que se pueden devolver. Ya puedes usar Deshacer en esta operación."
                    : "No queda ningún archivo que se pueda devolver con seguridad."
            } catch { self?.errorMessage = error.localizedDescription }
        }
    }

    func openFolder(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    private func recordInterruption(plan: OrganizerPlan, selected: Int, startedAt: Date, error: Error?) async {
        guard let history, let id = currentOperationID, !(error is OrganizerRollbackFailure) else { return }
        let folder = plan.baseFolder
        let reason = error?.localizedDescription
        do {
            try await Task.detached {
                try history.saveInterrupted(id: id, baseFolder: folder, selected: selected, startedAt: startedAt, reason: reason)
            }.value
            historyRevision += 1
        } catch {
            _ = try? await logger?.write(.warning, category: "organizador", message: "No se ha podido guardar el historial",
                                         metadata: ["tipo": String(reflecting: type(of: error))])
        }
    }

    private func finishCancelledOperation(_ coordinator: OperationCoordinator) async {
        if let currentOperationID { try? await coordinator.finish(id: currentOperationID) }
        self.currentOperationID = nil
        planningWorker = nil
        executionWorker = nil
        undoWorker = nil
        progress = nil
        state = plan == nil ? .idle : .ready
        errorMessage = "La operación se ha cancelado. No se ha sobrescrito ningún archivo."
        _ = try? await logger?.write(.warning, category: "organizador", message: "Operación cancelada")
    }

    private func finishFailedOperation(_ coordinator: OperationCoordinator, error: Error) async {
        if let currentOperationID { try? await coordinator.finish(id: currentOperationID) }
        self.currentOperationID = nil
        planningWorker = nil
        executionWorker = nil
        undoWorker = nil
        progress = nil
        state = plan == nil ? .idle : .ready
        errorMessage = error.localizedDescription
        // Fuera del cierre ya se muestra como error; no debe repetirse al salir más tarde.
        if let failure = error as? OrganizerRollbackFailure {
            if isShuttingDown { shutdownWarning = failure.localizedDescription } else { await loadRecoveries() }
        }
        _ = try? await logger?.write(.error, category: "organizador", message: "La operación ha fallado", metadata: ["tipo": String(reflecting: type(of: error))])
    }
}

struct OrganizerSelectionGroup: Sendable, Identifiable {
    let id: String
    let ids: Set<UUID>
    let formats: [Format]

    struct Format: Sendable, Identifiable {
        let id: String
        let ids: Set<UUID>
    }

    static func build(_ operations: [OrganizerMoveOperation]) -> [Self] {
        var categories: [String: Set<UUID>] = [:]
        var formats: [String: [String: Set<UUID>]] = [:]
        for operation in operations {
            categories[operation.category, default: []].insert(operation.id)
            formats[operation.category, default: [:]][operation.formatFolder, default: []].insert(operation.id)
        }
        return categories.keys.sorted().map { category in
            Self(id: category, ids: categories[category] ?? [], formats: (formats[category] ?? [:]).keys.sorted().map { format in
                Format(id: format, ids: formats[category]?[format] ?? [])
            })
        }
    }
}

/// FileManager permite estas operaciones desde un worker. Los dos servicios son inmutables
/// y el ViewModel solo ejecuta uno a la vez; una inyección debe respetar ese mismo contrato.
private struct OrganizerWorkerServices: @unchecked Sendable {
    let planner: OrganizerPlanner
    let fileManager: FileManager

    init(fileManager: FileManager) {
        planner = OrganizerPlanner(fileManager: fileManager)
        self.fileManager = fileManager
    }
}
