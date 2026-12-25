import Foundation
import SwiftUI
import UniversalDownloaderModule
import ZEUVECore

struct UniversalDownloaderCompletionView: View {
    @EnvironmentObject private var model: UniversalDownloaderViewModel
    let result: UniversalDownloadResult
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(completionTitle).font(.title.bold())
            if result.hasTotalFailure {
                Label(
                    "No se ha guardado ningún archivo. Consulta el detalle y la referencia técnica del elemento.",
                    systemImage: "exclamationmark.octagon.fill"
                )
                .foregroundStyle(.zeuveRed)
            }
            HStack(spacing: 20) {
                Label("\(SpanishCount.correct(result.completedCount))", systemImage: "checkmark.circle.fill").foregroundStyle(.zeuveGreen)
                Label("\(SpanishCount.skipped(result.skippedCount))", systemImage: "minus.circle.fill").foregroundStyle(.zeuveOrange)
                Label("\(SpanishCount.failed(result.failedCount))", systemImage: "xmark.circle.fill").foregroundStyle(.zeuveRed)
            }
            if !result.warnings.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(result.warnings, id: \.self) { warning in
                        Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.zeuveOrange)
                    }
                }
            }
            List {
                ForEach(result.items) { item in
                    VStack(alignment: .leading) {
                        Text(item.title).font(.headline)
                        Text(item.userMessage ?? item.status.spanishName).font(.caption).foregroundStyle(.zeuveSecondary)
                        if let reference = item.errorReference {
                            Text("Referencia: \(reference)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.zeuveSecondary)
                        }
                        if !item.outputFiles.isEmpty {
                            ForEach(item.outputFiles.prefix(5), id: \.self) { file in
                                Text(file.lastPathComponent).font(.caption2).foregroundStyle(.zeuveSecondary)
                                    .lineLimit(2).textSelection(.enabled)
                            }
                            if item.outputFiles.count > 5 {
                                Text("y \(item.outputFiles.count - 5) más").font(.caption2).foregroundStyle(.zeuveSecondary)
                            }
                        }
                    }
                }
                if !result.auxiliaryFiles.isEmpty {
                    Section("Archivos auxiliares") {
                        ForEach(result.auxiliaryFiles, id: \.self) { file in
                            Label(file.lastPathComponent, systemImage: "doc.text")
                        }
                    }
                }
            }
            HStack {
                Button("Abrir carpeta") { model.openOutputFolder() }
                if result.failedCount > 0 {
                    Button("Abrir registros") { model.openLogsFolder() }
                }
                Spacer()
                Button("Cerrar") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(minWidth: 620, minHeight: 430)
    }

    private var completionTitle: String {
        if result.wasCancelled { return result.outcome.statusText() }
        if result.hasTotalFailure { return "La descarga ha fallado" }
        if result.failedCount > 0 { return result.outcome.statusText() }
        return "Descarga completada"
    }
}
