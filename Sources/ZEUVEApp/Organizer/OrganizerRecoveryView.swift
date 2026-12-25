import SwiftUI
import OrganizerModule

/// Aviso permanente mientras quede una organización interrumpida por resolver.
struct OrganizerRecoveryBanner: View {
    @EnvironmentObject private var model: OrganizerViewModel

    var body: some View {
        ForEach(model.pendingRecoveries) { entry in
            GroupBox {
                HStack(spacing: 14) {
                    Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                        .font(.title2)
                        .foregroundStyle(.zeuveOrange)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Organización sin terminar en «\(entry.baseFolder.lastPathComponent)»").font(.headline)
                        Text(entry.headline).font(.caption).foregroundStyle(.zeuveSecondary)
                    }
                    Spacer()
                    Button("Revisar…") { Task { await model.reviewRecovery(entry) } }
                        .disabled(model.state.isBusy)
                }
                .padding(8)
            }
        }
    }
}

private struct OrganizerRecoverySheet: View {
    @ObservedObject var model: OrganizerViewModel
    let entry: OrganizerRecoveryEntry
    @State private var confirmKeep = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Organización sin terminar").font(.title2.bold())
            Text("ZEUVE se cerró o no pudo terminar mientras organizaba «\(entry.baseFolder.lastPathComponent)». Nada se moverá sin tu permiso y nunca se sobrescribirá un archivo.")
                .foregroundStyle(.zeuveSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(entry.headline).font(.headline)
            let issues = OrganizerIssue.list(from: entry.files)
            if issues.isEmpty {
                Text("Todos los archivos están en su sitio original.")
                Spacer()
            } else {
                OrganizerIssueRows(issues: issues)
            }
            HStack {
                Button("Más tarde") { model.reviewedRecovery = nil }
                    .keyboardShortcut(.cancelAction)
                Button("Mostrar carpeta") { model.openFolder(entry.baseFolder) }
                Button("Comprobar de nuevo") { Task { await model.reviewRecovery(entry) } }
                Spacer()
                Button("Dejar los archivos como están…") { confirmKeep = true }
                Button("Restaurar los verificables") { model.recover(entry) }
                    .buttonStyle(.borderedProminent)
                    .disabled(entry.moved == 0)
            }
        }
        .padding(24)
        .frame(width: 720, height: 520)
        .confirmationDialog("¿Dejar los archivos como están?", isPresented: $confirmKeep, titleVisibility: .visible) {
            Button("Dejar como están") { model.keepRecovery(entry) }
            Button("Cancelar", role: .cancel) { }
        } message: {
            Text("No se moverá ningún archivo. La operación pasará al Historial y podrás deshacerla desde allí.")
        }
    }
}

private struct OrganizerIssueRows: View {
    let issues: [OrganizerIssue]

    var body: some View {
        List(issues) { issue in
            VStack(alignment: .leading, spacing: 2) {
                Text(issue.name).font(.body.weight(.medium))
                if !issue.reason.isEmpty { Text(issue.reason).font(.caption) }
                if !issue.location.isEmpty {
                    Text(issue.location).font(.caption2).foregroundStyle(.zeuveSecondary)
                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(issue.location)
                }
            }
            .accessibilityElement(children: .combine)
        }
        .listStyle(.inset)
    }
}

private struct OrganizerIssuesSheet: View {
    let list: OrganizerIssueList
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(list.title).font(.title2.bold())
            Text(ZEUVEPlural.files(list.issues.count)).foregroundStyle(.zeuveSecondary)
            OrganizerIssueRows(issues: list.issues)
            HStack {
                Spacer()
                Button("Cerrar", action: close).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 680, height: 480)
    }
}

/// Resultados, avisos y recuperación del Organizador. Se aplica en la ventana
/// principal para que se vean también al deshacer desde el Historial.
struct OrganizerPresentations: ViewModifier {
    @ObservedObject var model: OrganizerViewModel

    func body(content: Content) -> some View {
        content
            .alert("No se ha podido completar la operación", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("Aceptar", role: .cancel) { model.errorMessage = nil }
            } message: {
                Text(model.errorMessage ?? "Error desconocido")
            }
            .alert("Aviso", isPresented: Binding(
                get: { model.warningMessage != nil },
                set: { if !$0 { model.warningMessage = nil } }
            )) {
                Button("Aceptar", role: .cancel) { model.warningMessage = nil }
            } message: {
                Text(model.warningMessage ?? "")
            }
            .alert("Una organización quedó a medias", isPresented: Binding(
                get: { model.recoveryPrompt != nil },
                set: { if !$0 { model.recoveryPrompt = nil } }
            ), presenting: model.recoveryPrompt) { entry in
                Button("Revisar") { Task { await model.reviewRecovery(entry) } }
                if entry.moved > 0 { Button("Restaurar los verificables") { model.recover(entry) } }
                Button("Más tarde", role: .cancel) { }
            } message: { entry in
                Text("Carpeta «\(entry.baseFolder.lastPathComponent)»: \(entry.headline).\nNo se ha movido nada al abrir ZEUVE. Puedes resolverlo ahora o más tarde desde el Organizador.")
            }
            .sheet(item: $model.completion) { completion in
                OrganizerCompletionView(
                    completion: completion,
                    openFolder: { folder in model.openFolder(folder) },
                    undo: { recordID in model.undoCompletion(recordID: recordID) },
                    close: { model.completion = nil }
                )
            }
            .sheet(item: $model.reviewedRecovery) { entry in
                OrganizerRecoverySheet(model: model, entry: entry)
            }
            .sheet(item: $model.issueList) { list in
                OrganizerIssuesSheet(list: list) { model.issueList = nil }
            }
    }
}
