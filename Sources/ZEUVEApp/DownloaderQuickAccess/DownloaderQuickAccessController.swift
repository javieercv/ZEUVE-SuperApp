import AppKit
import SwiftUI
import Combine

@MainActor
final class DownloaderQuickAccessController: NSObject, NSWindowDelegate {
    private let app: AppModel
    private let state = DownloaderQuickAccessState()
    private let reader = ActiveBrowserPageReader()
    private let openMainWindow: () -> Void
    private let openSettings: () -> Void
    private var statusItem: NSStatusItem?
    private var panel: NSPanel?
    private var preferenceObserver: AnyCancellable?
    private var themeObserver: AnyCancellable?
    private var captureTask: Task<Void, Never>?
    private var captureID: UUID?

    init(app: AppModel, openMainWindow: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.app = app
        self.openMainWindow = openMainWindow
        self.openSettings = openSettings
        super.init()
        preferenceObserver = app.downloaderQuickAccess.$isEnabled.removeDuplicates().sink { [weak self] enabled in
            self?.setStatusItemEnabled(enabled)
        }
        themeObserver = app.$theme.sink { [weak self] theme in
            self?.panel?.appearance = Self.appearance(for: theme)
        }
    }

    private func setStatusItemEnabled(_ enabled: Bool) {
        if enabled {
            guard statusItem == nil else { return }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            if let button = item.button {
                button.image = Self.zeuveIcon()
                button.toolTip = "ZEUVE · Descargar desde el navegador. Clic secundario para abrir, ajustar o salir."
                button.setAccessibilityLabel("ZEUVE: descargar desde la pestaña activa")
                button.target = self
                button.action = #selector(statusItemClicked)
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            }
            statusItem = item
        } else {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
            cancelCapture()
        }
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            let menu = NSMenu()
            for (title, action) in [
                ("Mostrar descarga rápida", #selector(showExistingDownload)),
                ("Abrir ZEUVE", #selector(showMainWindow)),
                ("Ajustes…", #selector(showSettings)),
                ("Salir de ZEUVE", #selector(quit))
            ] {
                let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
                item.target = self
                menu.addItem(item)
            }
            NSMenu.popUpContextMenu(menu, with: event, for: sender)
            return
        }

        // Capture the frontmost application before bringing our panel forward.
        let frontmost = NSWorkspace.shared.frontmostApplication
        let processIdentifier = frontmost?.processIdentifier
        let browser = frontmost?.bundleIdentifier.flatMap(QuickAccessBrowser.resolve(bundleIdentifier:))
        let isOwnApplication = processIdentifier == ProcessInfo.processInfo.processIdentifier
        showPanel()
        guard app.didFinishStarting else {
            state.message = "ZEUVE se está preparando. Vuelve a la página y pulsa el icono cuando termine el inicio."
            return
        }
        guard captureTask == nil else { return }
        guard app.canRestoreAllSettings, app.universalDownloader.canAcceptBrowserPage else {
            state.message = "Hay una operación en curso. Puedes seguir su progreso; vuelve a pulsar el icono desde el navegador cuando termine."
            return
        }
        // Clicking while configuring our panel only reveals the existing operation.
        guard !isOwnApplication else { return }
        guard let processIdentifier, let browser else {
            state.message = QuickAccessBrowserError.unsupportedBrowser.localizedDescription
            return
        }
        let target = QuickAccessBrowserTarget(browser: browser, processIdentifier: processIdentifier)
        capturePage(from: target)
    }

    private func capturePage(from target: QuickAccessBrowserTarget) {
        let identifier = UUID()
        captureID = identifier
        state.isReadingPage = true
        state.message = nil
        state.pendingURL = nil
        state.sourceName = target.browser.name
        captureTask = Task { [weak self, reader] in
            defer {
                if let self {
                    if self.captureID == identifier {
                        self.state.isReadingPage = false
                        self.captureID = nil
                    }
                    self.captureTask = nil
                }
            }
            do {
                let url = try await reader.readPage(from: target)
                try Task.checkCancellation()
                guard let self, self.captureID == identifier else { return }
                self.state.sourceName = "\(target.browser.name) · \(url.host ?? "Página web")"
                self.acceptPage(url)
            } catch is CancellationError {
                // A closed window or cancelled read must never start a later analysis.
            } catch {
                guard let self, self.captureID == identifier else { return }
                self.state.message = (error as? QuickAccessBrowserError ?? .unavailable).localizedDescription
            }
        }
    }

    private func acceptPage(_ url: URL) {
        let downloader = app.universalDownloader
        switch QuickAccessPageAction.resolve(
            url: url,
            existingInput: downloader.inputText,
            hasResults: !downloader.analyses.isEmpty,
            canAnalyze: app.canRestoreAllSettings && downloader.canAcceptBrowserPage
        ) {
        case .keepExisting:
            state.message = "Esta página ya está preparada. Se conserva tu selección y configuración."
        case .waitForOperation:
            state.pendingURL = url
            state.message = "Se ha leído la página, pero hay una operación en curso. Podrás analizarla cuando termine."
        case .offerReplacement:
            state.pendingURL = url
            state.message = "El Descargador ya contiene enlaces o una selección. Puedes conservarlos o sustituirlos por esta página."
        case .analyze:
            beginAnalysis(url)
        }
    }

    private func usePendingPage() {
        guard let url = state.pendingURL else { return }
        guard app.canRestoreAllSettings, app.universalDownloader.canAcceptBrowserPage else {
            state.message = "Espera a que termine la operación actual antes de sustituir el catálogo."
            return
        }
        beginAnalysis(url)
    }

    private func beginAnalysis(_ url: URL) {
        guard app.universalDownloader.analyseBrowserPage(url) else { return }
        state.pendingURL = nil
        state.message = "Selecciona el contenido y ajusta la descarga. Se utilizan tus valores habituales."
    }

    private func cancelCapture() {
        captureTask?.cancel()
        captureID = nil
        state.isReadingPage = false
        // The native event has a bounded timeout. Keep its task until it unwinds,
        // so repeated clicks cannot enqueue concurrent permission requests.
    }

    @objc private func showExistingDownload() { showPanel() }

    private func showPanel() {
        if panel == nil {
            let window = DownloaderQuickAccessPanel(
                contentRect: NSRect(x: 0, y: 0, width: 900, height: 730),
                styleMask: [.titled, .closable, .resizable, .utilityWindow],
                backing: .buffered,
                defer: false
            )
            window.title = "ZEUVE · Descarga rápida"
            window.identifier = NSUserInterfaceItemIdentifier("zeuve.downloader.quickAccess")
            window.minSize = NSSize(width: 740, height: 520)
            window.isReleasedWhenClosed = false
            window.hidesOnDeactivate = false
            window.isFloatingPanel = true
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            window.appearance = Self.appearance(for: app.theme)
            window.delegate = self
            window.contentView = NSHostingView(rootView: DownloaderQuickAccessView(
                state: state,
                downloader: app.universalDownloader,
                usePendingPage: { [weak self] in self?.usePendingPage() },
                cancelReading: { [weak self] in
                    self?.cancelCapture()
                    self?.state.message = "Lectura cancelada. Vuelve a la página y pulsa el icono para intentarlo de nuevo."
                },
                openMainWindow: { [weak self] in self?.showMainWindow() },
                openSettings: { [weak self] in self?.showSettings() }
            ))
            panel = window
            positionPanel(window)
        }
        app.universalDownloader.quickAccessPresented = true
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func positionPanel(_ window: NSWindow) {
        let buttonWindow = statusItem?.button?.window
        guard let screen = buttonWindow?.screen ?? NSScreen.main else { window.center(); return }
        let visible = screen.visibleFrame
        var frame = window.frame
        frame.size.width = min(frame.width, visible.width)
        frame.size.height = min(frame.height, visible.height)
        let rightEdge = buttonWindow?.frame.maxX ?? visible.maxX
        frame.origin = NSPoint(x: max(visible.minX, min(rightEdge - frame.width, visible.maxX - frame.width)), y: visible.maxY - frame.height)
        window.setFrame(frame, display: false)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { sender.attachedSheet == nil }

    func windowWillClose(_ notification: Notification) {
        cancelCapture()
        state.pendingURL = nil
        state.sourceName = nil
        state.message = nil
        app.universalDownloader.quickAccessPresented = false
    }

    @objc private func showMainWindow() {
        guard panel?.attachedSheet == nil else { return }
        panel?.close()
        app.selectModule(.universalDownloader)
        if let existing = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("zeuve-main-") == true }) {
            existing.deminiaturize(nil)
            existing.makeKeyAndOrderFront(nil)
        } else {
            openMainWindow()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func showSettings() {
        // A floating panel must not cover the shared Settings window.
        guard panel?.attachedSheet == nil else { return }
        panel?.close()
        openSettings()
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    func stop() {
        preferenceObserver?.cancel()
        themeObserver?.cancel()
        cancelCapture()
        panel?.contentView = nil
        panel?.close()
        panel = nil
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }

    private static func appearance(for theme: ThemePreference) -> NSAppearance? {
        switch theme {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    private static func zeuveIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let mark = NSAttributedString(string: "Z", attributes: [
                .font: NSFont.systemFont(ofSize: 17, weight: .heavy),
                .foregroundColor: NSColor.black
            ])
            mark.draw(at: NSPoint(x: (18 - mark.size().width) / 2, y: (18 - mark.size().height) / 2))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "ZEUVE"
        return image
    }
}

private final class DownloaderQuickAccessPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
