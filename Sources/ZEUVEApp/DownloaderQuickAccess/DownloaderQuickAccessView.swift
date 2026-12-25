import SwiftUI

@MainActor
final class DownloaderQuickAccessState: ObservableObject {
    @Published var isReadingPage = false
    @Published var message: String?
    @Published var sourceName: String?
    @Published var pendingURL: URL?
}

struct DownloaderQuickAccessView: View {
    @ObservedObject var state: DownloaderQuickAccessState
    @ObservedObject var downloader: UniversalDownloaderViewModel
    let usePendingPage: () -> Void
    let cancelReading: () -> Void
    let openMainWindow: () -> Void
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("ZEUVE · Descarga rápida", systemImage: "arrow.down.circle")
                        .font(.headline)
                    Spacer()
                    Button("Abrir ZEUVE", action: openMainWindow)
                    Button("Ajustes…", action: openSettings)
                }
                if let source = state.sourceName {
                    Text(source).font(.caption).foregroundStyle(.zeuveSecondary)
                }
                if state.isReadingPage {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Leyendo el enlace de la pestaña…")
                        Spacer()
                        Button("Cancelar", action: cancelReading)
                    }
                }
                if let message = state.message {
                    Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                if let url = state.pendingURL {
                    Text(url.absoluteString).font(.caption).lineLimit(2).textSelection(.enabled)
                    Button("Analizar esta página y sustituir el catálogo actual", action: usePendingPage)
                        .disabled(!downloader.canAcceptBrowserPage || state.isReadingPage)
                }
            }
            .padding(16)
            Divider()
            UniversalDownloaderView(presentation: .quickAccess)
                .environmentObject(downloader)
        }
    }
}
