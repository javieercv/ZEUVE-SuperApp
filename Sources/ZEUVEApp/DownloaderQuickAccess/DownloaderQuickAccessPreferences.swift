import Combine
import ServiceManagement
import ZEUVEStorage

@MainActor
final class DownloaderQuickAccessPreferences: ObservableObject {
    @Published private(set) var isEnabled = true
    @Published private(set) var loginStatus = SMAppService.mainApp.status
    @Published var errorMessage: String?

    private let settings: SettingsRepository?
    private static let enabledKey = "universalDownloader.quickAccess.enabled"
    private static let loginRequestedKey = "universalDownloader.quickAccess.launchAtLoginRequested"

    init(settings: SettingsRepository?) {
        self.settings = settings
        do {
            isEnabled = try settings?.value(forKey: Self.enabledKey, as: Bool.self) ?? true
        } catch {
            errorMessage = "No se ha podido leer la preferencia del icono de ZEUVE. Se muestra durante esta sesión."
        }
        // Read the effective system state; never register a login item on startup.
        refreshLoginStatus()
    }

    var loginIsRequested: Bool { loginStatus == .enabled || loginStatus == .requiresApproval }

    func refreshLoginStatus() { loginStatus = SMAppService.mainApp.status }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        do {
            guard let settings else { throw QuickAccessBrowserError.unavailable }
            try settings.set(enabled, forKey: Self.enabledKey)
        } catch {
            errorMessage = "El icono se ha actualizado para esta sesión, pero no se ha podido guardar la preferencia."
        }
    }

    func setLaunchAtLogin(_ requested: Bool) {
        refreshLoginStatus()
        do {
            if requested, !loginIsRequested {
                try SMAppService.mainApp.register()
            } else if !requested, loginIsRequested {
                try SMAppService.mainApp.unregister()
            }
            refreshLoginStatus()
            guard loginIsRequested == requested else {
                errorMessage = "macOS no ha aplicado el cambio de inicio de sesión. Revisa General > Ítems de inicio en Ajustes del Sistema."
                return
            }
            guard let settings else { throw QuickAccessBrowserError.unavailable }
            try settings.set(requested, forKey: Self.loginRequestedKey)
        } catch {
            refreshLoginStatus()
            errorMessage = "No se ha podido completar o guardar el cambio de inicio de sesión. El estado mostrado es el que comunica macOS."
        }
    }

    func restoreDefaults() -> [String] {
        errorMessage = nil
        setEnabled(true)
        var failures = errorMessage.map { ["Acceso rápido: \($0)"] } ?? []
        errorMessage = nil
        setLaunchAtLogin(false)
        if let errorMessage { failures.append("Inicio de sesión: \(errorMessage)") }
        errorMessage = nil
        return failures
    }
}
