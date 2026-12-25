import SwiftUI
import AppKit
import ZEUVECore

@main
struct ZEUVEApp: App {
    @StateObject private var model = AppModel()
    @NSApplicationDelegateAdaptor(AppLifecycleDelegate.self) private var lifecycleDelegate

    var body: some Scene {
        WindowGroup("ZEUVE", id: "zeuve-main") {
            ZEUVEWindowContent(model: model, lifecycleDelegate: lifecycleDelegate)
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1_180, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandMenu("ZEUVE") {
                ForEach(model.navigationModules) { module in
                    if let shortcut = model.shortcut(for: module.id), let key = shortcut.keyEquivalent {
                        Button(module.descriptor.commandTitle) { model.selectModule(module.id) }
                            .keyboardShortcut(key, modifiers: shortcut.eventModifiers)
                    } else {
                        Button(module.descriptor.commandTitle) { model.selectModule(module.id) }
                    }
                }
                if let shortcut = model.historyShortcut, let key = shortcut.keyEquivalent {
                    Button("Ver historial") { model.selection = .history }
                        .keyboardShortcut(key, modifiers: shortcut.eventModifiers)
                } else {
                    Button("Ver historial") { model.selection = .history }
                }
            }
        }
        Settings {
            SettingsView().disabled(model.isTerminating).environmentObject(model).frame(width: 920, height: 680)
        }
    }
}

@MainActor
final class AppLifecycleDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?
    private var terminationTask: Task<Void, Never>?
    private var startupTask: Task<Void, Never>?
    private var quickAccess: DownloaderQuickAccessController?

    func configure(model: AppModel, openMainWindow: @escaping () -> Void, openSettings: @escaping () -> Void) {
        guard quickAccess == nil else { return }
        self.model = model
        quickAccess = DownloaderQuickAccessController(app: model, openMainWindow: openMainWindow, openSettings: openSettings)
        // Application-owned startup survives closing the last SwiftUI window.
        startupTask = Task { await model.start() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model else { return .terminateNow }
        guard terminationTask == nil else { return .terminateLater }
        terminationTask = Task {
            if let operation = await model.coordinator.current() {
                let alert = NSAlert()
                alert.messageText = "Hay una operación en curso: \(operation.name)"
                alert.informativeText = "Al cancelar, los archivos que se estén organizando vuelven a su sitio. Deshacer una organización termina antes de salir. Una restauración del Limpiador se detiene y podrás continuarla después."
                alert.addButton(withTitle: "Seguir en ZEUVE")
                alert.addButton(withTitle: "Cancelar y salir")
                alert.buttons[0].keyEquivalent = "\r"
                alert.buttons[0].keyEquivalentModifierMask = []
                alert.window.defaultButtonCell = alert.buttons[0].cell as? NSButtonCell
                // Escape y Retorno eligen siempre la opción predeterminada segura.
                // El monitor solo vive mientras esta alerta es modal.
                let decisionMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    guard [53, 36, 76].contains(event.keyCode),
                          event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return event }
                    let handled = MainActor.assumeIsolated {
                        guard NSApp.modalWindow === alert.window else { return false }
                        NSApp.stopModal(withCode: .alertFirstButtonReturn)
                        return true
                    }
                    return handled ? nil : event
                }
                let response = alert.runModal()
                if let decisionMonitor { NSEvent.removeMonitor(decisionMonitor) }
                guard response == .alertSecondButtonReturn else {
                    terminationTask = nil
                    sender.reply(toApplicationShouldTerminate: false)
                    return
                }
            }
            startupTask?.cancel()
            quickAccess?.stop()
            // Se ejecuta incluso si el coordinador ya no muestra una operación: el diagnóstico
            // de motores también puede tener un proceso auxiliar brevemente activo.
            await model.terminateExternalProcesses()
            if let warning = model.organizer.shutdownWarning {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "Hay archivos sin restaurar"
                alert.informativeText = warning
                alert.addButton(withTitle: "Salir")
                alert.runModal()
            }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

private struct ZEUVEWindowContent: View {
    @ObservedObject var model: AppModel
    let lifecycleDelegate: AppLifecycleDelegate
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        RootView()
            .disabled(model.isTerminating)
            .environmentObject(model)
            .preferredColorScheme(model.theme.colorScheme)
            .onAppear {
                lifecycleDelegate.configure(
                    model: model,
                    openMainWindow: { openWindow(id: "zeuve-main") },
                    openSettings: { openSettings() }
                )
            }
    }
}


private extension KeyboardShortcutDescriptor {
    var keyEquivalent: KeyEquivalent? {
        guard key.count == 1, let character = key.first else { return nil }
        return KeyEquivalent(character)
    }
    var eventModifiers: EventModifiers {
        var value: EventModifiers = []
        if command { value.insert(.command) }; if option { value.insert(.option) }; if control { value.insert(.control) }; if shift { value.insert(.shift) }
        return value
    }
}
