import SwiftUI
import AppKit
import ZEUVECore
import ZEUVEStorage
import OrganizerModule

private enum GlobalHistoryLoadOutcome: Sendable {
    case success([GlobalHistoryEntry])
    case failure(String)
}

@MainActor
final class GlobalHistoryViewModel: ObservableObject {
    @Published var entries: [GlobalHistoryEntry] = []
    @Published var selectedModuleID: String?
    @Published var errorMessage: String?

    private let service: GlobalHistoryService?
    private let repository: HistoryRepository?
    private let presenters: [any ModuleHistoryPresenter]
    private var loadTask: Task<Void, Never>?

    init(storage: StorageContainer?) {
        service = storage.map { GlobalHistoryService(repository: $0.history) }
        repository = storage?.history
        presenters = BuiltInModuleCatalog.historyPresenters
    }

    func load(manifests: [ModuleManifest]) {
        loadTask?.cancel()
        guard let service else { entries = []; return }
        let presenters = self.presenters
        let moduleID = selectedModuleID
        let historyManifests = BuiltInModuleCatalog.historyManifests(from: manifests)
        loadTask = Task { [weak self] in
            let result = await Self.loadEntries(
                service: service,
                manifests: historyManifests,
                presenters: presenters,
                moduleID: moduleID
            )
            guard let self, !Task.isCancelled, self.selectedModuleID == moduleID else { return }
            switch result {
            case .success(let entries):
                self.entries = entries
                self.errorMessage = nil
            case .failure(let message):
                self.errorMessage = message
            }
        }
    }

    func deleteResolved(manifests: [ModuleManifest]) {
        guard let repository else { return }
        Task { [weak self] in
            do {
                try await Task.detached { try repository.deleteResolved() }.value
            } catch { self?.errorMessage = error.localizedDescription }
            self?.load(manifests: manifests)
        }
    }

    nonisolated private static func loadEntries(
        service: GlobalHistoryService,
        manifests: [ModuleManifest],
        presenters: [any ModuleHistoryPresenter],
        moduleID: String?
    ) async -> GlobalHistoryLoadOutcome {
        await Task.detached(priority: .userInitiated) {
            do {
                let identifiers = BuiltInModuleCatalog.historyIdentifiers(forSelectedIdentifier: moduleID)
                if identifiers.count == 1 {
                    return .success(try service.entries(
                        manifests: manifests,
                        presenters: presenters,
                        moduleID: identifiers[0],
                        limit: 500
                    ))
                }

                var combined: [GlobalHistoryEntry] = []
                for identifier in identifiers.compactMap({ $0 }) {
                    combined.append(contentsOf: try service.entries(
                        manifests: manifests,
                        presenters: presenters,
                        moduleID: identifier,
                        limit: 500
                    ))
                }
                let entries = combined.sorted { $0.record.createdAt > $1.record.createdAt }.prefix(500).map { $0 }
                return .success(entries)
            } catch {
                return .failure(error.localizedDescription)
            }
        }.value
    }
}

struct GlobalHistoryView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var model: GlobalHistoryViewModel

    var body: some View {
        GlobalHistoryContent(organizer: app.organizer)
            .environmentObject(app)
            .environmentObject(model)
    }
}

private struct GlobalHistoryContent: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var model: GlobalHistoryViewModel
    @ObservedObject var organizer: OrganizerViewModel
    @State private var undoCandidate: GlobalHistoryEntry?
    @State private var confirmDeletion = false

    var body: some View {
        VStack(spacing: 0) {
            filterBar
            Divider()
            if model.entries.isEmpty {
                ContentUnavailableView(
                    "Todavía no hay operaciones",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Las operaciones de los módulos aparecerán aquí.")
                )
            } else {
                List(model.entries) { entry in historyRow(entry) }.listStyle(.inset)
            }
        }
        .navigationTitle("Historial")
        .toolbar {
            Button("Borrar historial…") { confirmDeletion = true }
                .disabled(model.entries.isEmpty || organizer.state.isBusy || app.activeOperation != nil)
            Button("Actualizar") { model.load(manifests: app.modules) }
        }
        .task { model.load(manifests: app.modules) }
        .onChange(of: model.selectedModuleID) { _, _ in model.load(manifests: app.modules) }
        .onChange(of: organizer.historyRevision) { _, _ in model.load(manifests: app.modules) }
        .alert("No se ha podido completar la acción en el historial", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("Aceptar", role: .cancel) { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "Error desconocido") }
        .confirmationDialog("¿Deshacer esta organización?", isPresented: Binding(
            get: { undoCandidate != nil }, set: { if !$0 { undoCandidate = nil } }
        ), titleVisibility: .visible, presenting: undoCandidate) { entry in
            Button("Deshacer") { organizer.undo(recordID: entry.id) }
            Button("Cancelar", role: .cancel) { }
        } message: { entry in
            Text("Los archivos de «\(entry.presentation.title)» volverán a su sitio original. No se sobrescribirá ninguno; los que no puedan volver se mostrarán al terminar.")
        }
        .confirmationDialog("¿Borrar el historial resuelto?", isPresented: $confirmDeletion, titleVisibility: .visible) {
            Button("Borrar historial", role: .destructive) { model.deleteResolved(manifests: app.modules) }
            Button("Cancelar", role: .cancel) { }
        } message: {
            Text("Se borran los registros de todos los módulos, no tus archivos. Se conservan las operaciones que aún se pueden deshacer y las pendientes de recuperar. El Descargador dejará de recordar qué elementos ya descargó. No se puede deshacer.")
        }
    }

    private var filterBar: some View {
        HStack {
            Picker("Módulo", selection: $model.selectedModuleID) {
                Text("Todos los módulos").tag(String?.none)
                ForEach(app.modules) { module in
                    Label(module.name, systemImage: module.presentation.systemImage).tag(Optional(module.identifier))
                }
            }.frame(maxWidth: 340)
            Spacer()
            Text(ZEUVEPlural.operations(model.entries.count)).font(.caption).foregroundStyle(.secondary)
        }.padding(14)
    }

    private func historyRow(_ entry: GlobalHistoryEntry) -> some View {
        let record = entry.record
        let isOrganizer = record.moduleID == organizerModuleIdentifier
        return HStack(alignment: .top, spacing: 14) {
            Image(systemName: entry.moduleIcon).font(.title2).frame(width: 32).foregroundStyle(statusColor(record.status))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(entry.presentation.title).font(.headline)
                    Text(entry.moduleName).font(.caption.weight(.medium)).padding(.horizontal, 7).padding(.vertical, 2).background(.quaternary, in: Capsule())
                }
                Text("\(statusText(record)) · \(record.createdAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption.weight(.medium))
                Text(entry.presentation.subtitle).font(.caption).foregroundStyle(.secondary)
                ForEach(entry.presentation.details, id: \.self) { detail in Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(2) }
            }
            Spacer()
            if isOrganizer, (record.summary?.counts["undoIssues"] ?? 0) > 0 {
                Button("Ver pendientes…") { organizer.showIssues(recordID: record.id) }
            }
            if let output = entry.presentation.outputFolder {
                Button("Abrir") { NSWorkspace.shared.open(output) }
                    .accessibilityLabel("Abrir la carpeta de \(entry.presentation.title)")
            }
            if isOrganizer {
                if record.undoAvailable {
                    Button(record.status == .completed ? "Deshacer…" : "Reintentar…") { undoCandidate = entry }
                        .disabled(organizer.state.isBusy || app.activeOperation != nil)
                } else if record.status == .partiallyUndone || record.status == .undoUnavailable {
                    Button("Comprobar de nuevo") { organizer.revalidateUndo(recordID: record.id) }
                        .help("Comprueba si alguno de los archivos pendientes ya se puede devolver.")
                        .disabled(organizer.state.isBusy)
                }
            }
        }.padding(.vertical, 7)
    }

    private func statusText(_ record: OperationHistoryRecord) -> String {
        switch record.status {
        case .completed: return "Completada"
        case .cancelled: return "Cancelada"
        case .failed: return "Fallida"
        case .undone: return "Deshecha"
        case .partiallyUndone: return "Deshecha en parte"
        case .undoUnavailable: return record.undoAvailable ? "Pendiente de deshacer" : "No se puede deshacer"
        case .queued, .running, .cancelling: return "Sin terminar"
        }
    }

    private func statusColor(_ status: OperationStatus) -> Color {
        switch status {
        case .completed: return .green
        case .cancelled: return .orange
        case .failed, .undoUnavailable: return .red
        case .undone: return .blue
        case .partiallyUndone: return .orange
        default: return .secondary
        }
    }
}

struct OrganizerGlobalHistoryPresenter: ModuleHistorySummaryPresenter {
    let moduleID = organizerModuleIdentifier

    func summary(for record: OperationHistoryRecord) -> OperationHistorySummary? {
        if let summary = record.summary { return summary }
        guard let payload = try? JSONDecoder().decode(OrganizerHistoryPayload.self, from: record.payload) else { return nil }
        return OrganizerHistoryService.summary(payload)
    }

    func presentation(for record: OperationHistoryRecord) -> ModuleHistoryPresentation {
        if let summary = summary(for: record) {
            return ModuleHistoryPresentation(title: summary.title, subtitle: summary.subtitle,
                                             details: summary.details, outputFolder: summary.outputFolder)
        }
        guard let payload = try? JSONDecoder().decode(OrganizerHistoryPayload.self, from: record.payload) else {
            return GenericModuleHistoryPresenter(moduleID: moduleID).presentation(for: record)
        }
        let execution = payload.execution
        return ModuleHistoryPresentation(
            title: execution.baseFolder.lastPathComponent,
            subtitle: "\(execution.moved) archivos organizados",
            details: payload.undoDetails,
            outputFolder: execution.baseFolder
        )
    }
}
