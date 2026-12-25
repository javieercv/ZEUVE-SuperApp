import SwiftUI
import AppKit
import ServiceManagement

struct DownloaderQuickAccessSettingsView: View {
    @ObservedObject var preferences: DownloaderQuickAccessPreferences

    private let help = ContextualHelpTopic(
        "Descargar desde el navegador",
        explanation: "Al pulsar el icono de ZEUVE en la barra de menús, se lee únicamente el enlace de la pestaña activa de un navegador compatible. macOS puede pedir permiso de Automatización. Se analiza con los motores y preferencias del Descargador; no se observan otras pestañas ni se importan cookies automáticamente.",
        recommendation: "Abre la página en Safari, Brave, Chrome, Edge, Chromium, Vivaldi u Opera y pulsa el icono. La detección depende del contenido que pueda resolver el Descargador."
    )

    var body: some View {
        Section {
            HStack {
                Toggle("Mostrar el icono de ZEUVE en la barra de menús", isOn: Binding(
                    get: { preferences.isEnabled }, set: { preferences.setEnabled($0) }
                ))
                ContextualHelpButton(topic: help)
            }
            Toggle("Abrir ZEUVE al iniciar sesión", isOn: Binding(
                get: { preferences.loginIsRequested }, set: { preferences.setLaunchAtLogin($0) }
            ))
            if preferences.loginStatus == .requiresApproval {
                Label("Pendiente de autorización en Ajustes del Sistema", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.zeuveOrange)
                Button("Abrir ítems de inicio") { SMAppService.openSystemSettingsLoginItems() }
            } else {
                LabeledContent("Inicio de sesión efectivo", value: loginStatusText)
            }
            if let error = preferences.errorMessage {
                Text(error).font(.callout).foregroundStyle(.zeuveOrange)
            }
        } header: {
            Text("Acceso rápido al Descargador")
        } footer: {
            Text("El icono permite analizar y descargar sin abrir la ventana principal. Cerrar las ventanas mantiene ZEUVE disponible; Salir de ZEUVE detiene la aplicación y sus operaciones. El inicio con macOS es opcional y no se activa automáticamente.").foregroundStyle(.zeuveSecondary)
        }
        .onAppear { preferences.refreshLoginStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            preferences.refreshLoginStatus()
        }
    }

    private var loginStatusText: String {
        switch preferences.loginStatus {
        case .enabled: "Activado"
        case .requiresApproval: "Pendiente de autorización"
        case .notRegistered: "Desactivado"
        case .notFound: "No disponible en esta ubicación"
        @unknown default: "No disponible"
        }
    }
}
