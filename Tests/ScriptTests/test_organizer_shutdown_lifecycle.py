"""Regresiones con el OrganizerViewModel real y servicios compilados por SwiftPM."""

import os
import platform
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


@unittest.skipUnless(platform.system() == "Darwin", "Requiere SwiftUI de macOS")
class OrganizerShutdownLifecycleTests(unittest.TestCase):
    def test_shutdown_rollback_undo_progress_and_large_selection(self):
        products = ROOT / ".build/debug"
        targets = ["OrganizerModule", "ZEUVEStorage", "ZEUVEOperations", "ZEUVECore"]
        objects = []
        for target in targets:
            archive = products / f"lib{target}.a"
            if archive.exists():
                objects.append(str(archive))
            else:
                objects.extend(str(path) for path in (products / f"{target}.build").glob("*.swift.o"))
        self.assertTrue(objects, "Ejecutar swift test antes del arnés")
        harness = r'''
import Foundation
import Combine
import OrganizerModule
import ZEUVECore
import ZEUVEStorage
import ZEUVEOperations

final class SlowFileManager: FileManager, @unchecked Sendable {
    private let lock = NSLock()
    private var moved = 0
    var count: Int { lock.lock(); defer { lock.unlock() }; return moved }
    override func moveItem(at srcURL: URL, to dstURL: URL) throws {
        Thread.sleep(forTimeInterval: 0.002)
        try super.moveItem(at: srcURL, to: dstURL)
        lock.lock(); moved += 1; lock.unlock()
    }
}

final class FailingRollbackFileManager: FileManager, @unchecked Sendable {
    private let lock = NSLock()
    private var destination: URL?
    private let delay: TimeInterval
    init(delay: TimeInterval = 0) { self.delay = delay; super.init() }
    var didMove: Bool { lock.lock(); defer { lock.unlock() }; return destination != nil }
    override func moveItem(at srcURL: URL, to dstURL: URL) throws {
        if srcURL == destination { throw NSError(domain: "Test.Restore", code: 2) }
        try super.moveItem(at: srcURL, to: dstURL)
        lock.lock(); destination = dstURL; lock.unlock()
        Thread.sleep(forTimeInterval: delay)
    }
    override func attributesOfItem(atPath path: String) throws -> [FileAttributeKey: Any] {
        if path == destination?.path { throw NSError(domain: "Test.Fingerprint", code: 1) }
        return try super.attributesOfItem(atPath: path)
    }
}

@main
struct ShutdownRegression {
    @MainActor
    static func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<20_000 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(1))
        }
        preconditionFailure("No se alcanzó el estado esperado")
    }

    @MainActor
    static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("zeuve-organizer-shutdown-" + UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let database = try SQLiteDatabase(url: root.appendingPathComponent("history.sqlite"))
        let settings = try SettingsRepository(database: database)
        let repository = try HistoryRepository(database: database)
        let history = OrganizerHistoryService(repository: repository)
        let folder = root.appendingPathComponent("files")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for index in 0..<2_000 {
            try Data("original-\(index)".utf8).write(to: folder.appendingPathComponent("file-\(index).pdf"))
        }
        let coordinator = OperationCoordinator()
        let slow = SlowFileManager()
        let model = OrganizerViewModel(coordinator: coordinator, settings: settings, history: history, fileManager: slow)
        model.setFolder(folder)
        var updates = 0
        let subscription = model.$progress.sink { if $0 != nil { updates += 1 } }
        let started = Date()
        model.analyze()
        try await waitUntil { model.state == .ready && model.canExecute }
        let analysisTime = Date().timeIntervalSince(started)
        precondition(model.plan?.operations.count == 2_000)
        precondition(updates <= Int(analysisTime * 10) + 5, "Progreso de análisis sin acotar: \(updates)")
        print("Análisis 2000: \(updates) actualizaciones en \(analysisTime) s")
        updates = 0
        model.execute()
        try await waitUntil { slow.count >= 10 }
        let shutdownStarted = Date()
        await model.cancelAndWait()
        precondition(await coordinator.current() == nil)
        precondition(slow.count < 4_000, "La cancelación debe ocurrir a mitad de organización")
        for index in 0..<2_000 {
            let url = folder.appendingPathComponent("file-\(index).pdf")
            precondition((try? String(contentsOf: url, encoding: .utf8)) == "original-\(index)")
        }
        precondition(model.progress == nil && model.shutdownWarning == nil)
        try await Task.sleep(for: .milliseconds(150))
        precondition(model.progress == nil, "No puede reaparecer progreso tardío")
        model.analyze()
        precondition(!model.state.isBusy, "No se admiten operaciones después del cierre")
        await model.cancelAndWait()
        subscription.cancel()
        print("Salida durante organización: todos en origen, coordinador libre, \(updates) actualizaciones; espera \(Date().timeIntervalSince(shutdownStarted)) s")

        // Un cierre anterior al arranque de la tarea no puede dejar un worker huérfano.
        let early = OrganizerViewModel(coordinator: coordinator, settings: settings, history: history)
        early.setFolder(folder)
        early.analyze()
        await early.cancelAndWait()
        precondition(await coordinator.current() == nil && early.progress == nil)

        // Deshacer no se cancela: espera hasta restaurar también el último archivo.
        let undoFolder = root.appendingPathComponent("undo")
        try fm.createDirectory(at: undoFolder, withIntermediateDirectories: true)
        for index in 0..<80 { try Data("undo-\(index)".utf8).write(to: undoFolder.appendingPathComponent("\(index).pdf")) }
        let result = try OrganizerExecutor(journal: history.journalRepository()).execute(plan: OrganizerPlanner().buildPlan(folder: undoFolder))
        let undoFM = SlowFileManager()
        let undoHistory = OrganizerHistoryService(repository: repository, fileManager: undoFM)
        try undoHistory.save(result)
        let undoModel = OrganizerViewModel(coordinator: coordinator, settings: settings, history: undoHistory)
        undoModel.undo(recordID: result.operationID)
        try await waitUntil { undoFM.count >= 2 }
        await undoModel.cancelAndWait()
        precondition(undoFM.count == 80 && undoModel.progress == nil)
        precondition(await coordinator.current() == nil)
        for index in 0..<80 { precondition(fm.fileExists(atPath: undoFolder.appendingPathComponent("\(index).pdf").path)) }
        precondition(try repository.record(id: result.operationID)?.status == .undone)
        print("Salida durante deshacer: 80/80 restaurados")

        // La salida posterior al último move espera también la escritura del historial.
        let finishedFolder = root.appendingPathComponent("finished")
        try fm.createDirectory(at: finishedFolder, withIntermediateDirectories: true)
        try Data("done".utf8).write(to: finishedFolder.appendingPathComponent("a.pdf"))
        let finishedFM = SlowFileManager()
        let finished = OrganizerViewModel(coordinator: coordinator, settings: settings, history: history, fileManager: finishedFM)
        finished.setFolder(finishedFolder)
        finished.analyze()
        try await waitUntil { finished.canExecute }
        finished.execute()
        try await waitUntil { finishedFM.count == 1 }
        await finished.cancelAndWait()
        precondition(finished.completion?.undoRecordID != nil)
        precondition(await coordinator.current() == nil)

        let completed = OrganizerViewModel(coordinator: coordinator, settings: settings, history: history)
        completed.setFolder(folder)
        completed.analyze()
        try await waitUntil { completed.canExecute }
        var executionUpdates = 0
        let executionSubscription = completed.$progress.sink { if $0 != nil { executionUpdates += 1 } }
        executionUpdates = 0
        let executionStarted = Date()
        completed.execute()
        try await waitUntil { completed.completion != nil && completed.canPlan }
        let executionTime = Date().timeIntervalSince(executionStarted)
        precondition(completed.completion?.moved == 2_000)
        precondition(executionUpdates <= Int(executionTime * 10) + 5)
        await completed.cancelAndWait()
        precondition(completed.progress == nil)
        executionSubscription.cancel()
        print("Organización 2000: \(executionUpdates) actualizaciones en \(executionTime) s; historial guardado")

        let failedFolder = root.appendingPathComponent("failed")
        try fm.createDirectory(at: failedFolder, withIntermediateDirectories: true)
        let privateName = "NOMBRE-PRIVADO.pdf"
        try Data("original".utf8).write(to: failedFolder.appendingPathComponent(privateName))
        let logFolder = root.appendingPathComponent("logs")
        let logger = try LocalLogger(directory: logFolder)
        let failed = OrganizerViewModel(coordinator: coordinator, settings: settings, history: history, logger: logger, fileManager: FailingRollbackFileManager())
        failed.setFolder(failedFolder)
        failed.analyze()
        try await waitUntil { failed.canExecute }
        failed.execute()
        try await waitUntil { failed.errorMessage != nil && failed.canExecute }
        await failed.cancelAndWait()
        precondition(failed.shutdownWarning == nil, "Un error ya mostrado no se repite al salir más tarde")
        precondition(failed.errorMessage?.contains("1 archivo") == true)
        let logs = try fm.contentsOfDirectory(at: logFolder, includingPropertiesForKeys: nil)
            .map { try String(contentsOf: $0, encoding: .utf8) }.joined()
        precondition(!logs.contains(privateName) && !logs.contains(root.path))
        print("Restauración incompleta: aviso con ubicación y registros sin rutas ni nombres")

        // Si la restauración falla durante el propio cierre, sí debe quedar aviso.
        let closingFolder = root.appendingPathComponent("closing")
        try fm.createDirectory(at: closingFolder, withIntermediateDirectories: true)
        try Data("original".utf8).write(to: closingFolder.appendingPathComponent(privateName))
        let closingFM = FailingRollbackFileManager(delay: 0.3)
        let closing = OrganizerViewModel(coordinator: coordinator, settings: settings, history: history, fileManager: closingFM)
        closing.setFolder(closingFolder)
        closing.analyze()
        try await waitUntil { closing.canExecute }
        closing.execute()
        try await waitUntil { closingFM.didMove }
        await closing.cancelAndWait()
        precondition(closing.shutdownWarning?.contains(privateName) == true)

        // Selección y búsqueda de 60.000 elementos: trabajo derivado fuera del actor principal.
        let largePlan = await Task.detached {
            let operations = (0..<60_000).map { index in
                OrganizerMoveOperation(source: folder.appendingPathComponent("\(index).pdf"), destination: folder.appendingPathComponent("Documentos/PDF/\(index).pdf"), reason: "Prueba", category: "Documentos", formatFolder: "PDF", groupKey: nil, conflict: false, sourceFingerprint: .init(size: 1, modificationTimeNanoseconds: 0))
            }
            return OrganizerPlan(baseFolder: folder, operations: operations, ignored: [], options: .init(), subfolderCount: 0)
        }.value
        let large = OrganizerViewModel(coordinator: coordinator, settings: settings, history: history)
        var maxGap = 0.0
        let heartbeat = Task { @MainActor in
            var last = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(10))
                let now = Date(); maxGap = max(maxGap, now.timeIntervalSince(last)); last = now
            }
        }
        large.plan = largePlan
        large.selectAll()
        try await waitUntil { large.planSummary?.files == 60_000 && large.selectionGroups.count == 1 }
        large.toggle(largePlan.operations[0])
        try await waitUntil { large.planSummary?.files == 59_999 }
        large.searchText = "59999.pdf"
        try await waitUntil { large.filteredOperations.count == 1 }
        heartbeat.cancel()
        precondition(maxGap < 1, "Bloqueo del actor principal: \(maxGap) s")
        print("60000: selección individual y búsqueda; pausa máxima \(maxGap) s")
        print("PASS: organización, deshacer, historial, cierre temprano y progreso acotado")
    }
}
'''
        # Las autoclosures de precondition no admiten await ni throws.
        harness = harness.replace(
            "precondition(await coordinator.current() == nil)",
            "precondition((await coordinator.current()) == nil)",
        )
        lines = []
        serial = 0
        for line in harness.splitlines():
            if "precondition(" in line and "await coordinator.current()" in line:
                serial += 1
                lines.append(f"        let current{serial} = await coordinator.current()")
                line = line.replace("(await coordinator.current())", f"current{serial}")
                line = line.replace("await coordinator.current()", f"current{serial}")
            if "precondition(try repository.record" in line:
                lines.append("        let storedUndo = try repository.record(id: result.operationID)")
                line = "        precondition(storedUndo?.status == .undone)"
            lines.append(line)
        harness = "\n".join(lines)
        with tempfile.TemporaryDirectory(prefix="zeuve-organizer-shutdown-") as directory:
            folder = Path(directory)
            source = folder / "Regression.swift"
            binary = folder / "regression"
            source.write_text(harness)
            compiled = subprocess.run(
                ["swiftc", "-swift-version", "6", "-parse-as-library",
                 "-module-cache-path", str(folder / "cache"),
                 "-I", str(products), "-I", str(products / "Modules"),
                 "-I", str(ROOT / "Sources/CSQLite"),
                 str(ROOT / "Sources/ZEUVEApp/Organizer/OrganizerViewModel.swift"),
                 str(source), *objects, "-o", str(binary)],
                capture_output=True, text=True, timeout=120,
            )
            self.assertEqual(compiled.returncode, 0, compiled.stderr)
            result = subprocess.run([str(binary)], capture_output=True, text=True, timeout=90)
            self.assertEqual(result.returncode, 0, result.stderr[-5000:])
            self.assertIn("PASS: organización", result.stdout)
            print(result.stdout)


    def test_virtual_range_extremes(self):
        preview = (ROOT / "Sources/ZEUVEApp/Organizer/OrganizerPlanView.swift").read_text()
        self.assertIn("enum OrganizerVirtualization", preview)
        pure = preview[preview.index("enum OrganizerVirtualization {"):preview.index("private struct OrganizerVisibleRangeKey")]
        harness = r'''
import Foundation
@main struct RangeRegression {
    static func main() {
        func range(_ offset: CGFloat, _ height: CGFloat, _ row: CGFloat, _ count: Int) -> Range<Int> {
            OrganizerVirtualization.visibleRange(offset: offset, viewportHeight: height, rowHeight: row, count: count)
        }
        precondition(range(0, 100, 56, 0).isEmpty)
        precondition(range(0, 100, 56, -1).isEmpty)
        precondition(range(0, 100, 56, 1) == 0..<1)
        precondition(range(0, 560, 56, 2_000) == 0..<14)
        precondition(range(560, 560, 56, 60_000) == 6..<24)
        precondition(range(-56, 112, 56, 60_000) == 0..<5)
        precondition(range(-112, 112, 56, 60_000).isEmpty)
        precondition(range(3_360_000, 560, 56, 60_000).isEmpty)
        for count in [1, 2_000, 60_000] {
            let total = CGFloat(count) * 56
            precondition(range(total - 1, 560, 56, count).upperBound == count)
            precondition(range(total + 1, 560, 56, count).isEmpty)
            for offset in stride(from: -1000.0, through: Double(total + 1000), by: 31_337) {
                let result = range(offset, 760, 56, count)
                precondition(result.lowerBound >= 0 && result.upperBound <= count)
                precondition(result.count <= 23)
            }
        }
        for value in [CGFloat.nan, .infinity, -.infinity] {
            precondition(range(value, 760, 56, 60_000).isEmpty)
            precondition(range(0, value, 56, 60_000).isEmpty)
            precondition(range(0, 760, value, 60_000).isEmpty)
        }
        for value: CGFloat in [0, -1] {
            precondition(range(0, value, 56, 60_000).isEmpty)
            precondition(range(0, 760, value, 60_000).isEmpty)
        }
        precondition(range(.greatestFiniteMagnitude, 760, 56, 60_000).isEmpty)
        precondition(range(-.greatestFiniteMagnitude, 760, 56, 60_000).isEmpty)
        precondition(range(0, .greatestFiniteMagnitude, 56, 60_000) == 0..<60_000)
        precondition(range(0, 760, .leastNonzeroMagnitude, 60_000) == 0..<60_000)
        precondition(range(0, 760, .greatestFiniteMagnitude, 60_000).isEmpty)
        precondition(range(0, 760, 56, Int.max).lowerBound == 0)
        print("PASS: rango puro; 0, 1, 2000, 60000; extremos, no finitos y desbordamientos")
    }
}
'''
        with tempfile.TemporaryDirectory(prefix="zeuve-organizer-range-") as directory:
            folder = Path(directory)
            source = folder / "Range.swift"
            binary = folder / "range"
            source.write_text(harness + "\n" + pure)
            compiled = subprocess.run(
                ["swiftc", "-swift-version", "6", "-parse-as-library",
                 "-module-cache-path", str(folder / "cache"), str(source), "-o", str(binary)],
                capture_output=True, text=True, timeout=120,
            )
            self.assertEqual(compiled.returncode, 0, compiled.stderr)
            result = subprocess.run([str(binary)], capture_output=True, text=True, timeout=10)
            self.assertEqual(result.returncode, 0, result.stderr)
            print(result.stdout)

    def test_preview_virtualizes_arbitrary_jumps(self):
        products = ROOT / ".build/debug"
        targets = ["OrganizerModule", "ZEUVEStorage", "ZEUVEOperations", "ZEUVECore"]
        objects = []
        for target in targets:
            archive = products / f"lib{target}.a"
            if archive.exists():
                objects.append(str(archive))
            else:
                objects.extend(str(path) for path in (products / f"{target}.build").glob("*.swift.o"))
        self.assertTrue(objects, "Ejecutar swift build antes del arnés")
        # Solo las copias temporales incorporan contadores y abren los omitidos.
        # Se compilan OrganizerView, OrganizerPlanView y ViewModel reales completos.
        source_root = Path(os.environ.get("ZEUVE_ORG6_BASELINE", ROOT / "Sources/ZEUVEApp/Organizer"))
        preview = (source_root / "OrganizerPlanView.swift").read_text()
        for method, argument, path in [
            ("operationRow", "_ operation: OrganizerMoveOperation", "operation.source.lastPathComponent"),
            ("ignoredRow", "_ item: OrganizerIgnoredItem", "item.url.lastPathComponent"),
        ]:
            marker = f"    private func {method}({argument}) -> some View {{"
            if marker not in preview:
                continue
            start = preview.index(marker)
            end = preview.index("\n    private func ", start + len(marker))
            section = preview[start:end]
            section = section.replace("        HStack", f"        RenderProbe.construct({path})\n        return HStack", 1)
            close = section.rindex("\n    }")
            section = section[:close] + f"\n        .onAppear {{ RenderProbe.live.insert({path}) }}\n        .onDisappear {{ RenderProbe.live.remove({path}) }}" + section[close:]
            preview = preview[:start] + section + preview[end:]
        # También instrumenta los omitidos de la versión anterior para la regresión.
        preview = preview.replace("ForEach(plan.ignored) { item in", "ForEach(plan.ignored) { item in\n                            let _ = RenderProbe.construct(item.url.lastPathComponent)")
        preview = preview.replace(
            'DisclosureGroup("Elementos omitidos (\\(plan.ignored.count))") {',
            'DisclosureGroup("Elementos omitidos (\\(plan.ignored.count))", isExpanded: .constant(true)) {',
        )
        preview = preview.replace("    var body: some View {", "    var body: some View {\n        RenderProbe.planBodies += 1\n        return", 1)
        organizer = (source_root / "OrganizerView.swift").read_text().replace("    var body: some View {", "    var body: some View {\n        RenderProbe.pageBodies += 1\n        return", 1)
        harness = r'''
import Foundation
import AppKit
import SwiftUI
import OrganizerModule
import ZEUVECore
import ZEUVEStorage
import ZEUVEOperations

@MainActor enum RenderProbe {
    static var pageBodies = 0
    static var planBodies = 0
    static var built = 0
    static var live: Set<String> = []
    static func construct(_ name: String) { built += 1 }
}
@main struct PreviewRegression {
    @MainActor static func scrollViews(_ view: NSView) -> [NSScrollView] {
        ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap { scrollViews($0) }
    }
    @MainActor static func settle(_ host: NSView) async throws {
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(80))
        host.layoutSubtreeIfNeeded()
    }
    @MainActor static func jump(_ scroll: NSScrollView, fraction: CGFloat, host: NSView) async throws -> Double {
        let started = Date()
        let clip = scroll.contentView
        let document = scroll.documentView!
        precondition(document.isFlipped)
        let y = max(0, document.bounds.height - clip.bounds.height) * fraction
        clip.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(clip)
        try await settle(host)
        return Date().timeIntervalSince(started)
    }
    @MainActor static func exercise(_ scroll: NSScrollView, host: NSView, prefix: String) async throws {
        precondition(scroll.documentView!.bounds.height > 1_000_000, "No se aloja la lista completa")
        var maximumBuilt = 0
        var maximumLive = 0
        var maximumJump = 0.0
        for fraction: CGFloat in [1, 0, 0.5, 1, 0, 0.5, 1, 0, 0.5, 1, 0.01, 0.99, 1] {
            RenderProbe.built = 0
            RenderProbe.pageBodies = 0
            RenderProbe.planBodies = 0
            let elapsed = try await jump(scroll, fraction: fraction, host: host)
            maximumBuilt = max(maximumBuilt, RenderProbe.built)
            maximumLive = max(maximumLive, RenderProbe.live.count)
            maximumJump = max(maximumJump, elapsed)
            precondition(RenderProbe.pageBodies == 0 && RenderProbe.planBodies == 0, "El scroll invalida la página")
            precondition(elapsed < 1, "Salto de \(prefix): \(elapsed) s")
            precondition(RenderProbe.built < 200, "Filas construidas en salto: \(RenderProbe.built)")
            precondition(RenderProbe.live.count < 100, "Filas vivas: \(RenderProbe.live.count)")
            if fraction == 1 {
                precondition(RenderProbe.live.contains("\(prefix)59999.pdf"), "Final en blanco: \(RenderProbe.live.sorted())")
            } else if fraction == 0 {
                precondition(RenderProbe.live.contains("\(prefix)0.pdf"), "Principio en blanco: \(RenderProbe.live.sorted())")
            } else if fraction == 0.5 {
                precondition(RenderProbe.live.contains { name in
                    let number = Int(name.dropFirst(prefix.count).dropLast(4)) ?? -1
                    return (29_900...30_100).contains(number)
                }, "Mitad en blanco: \(RenderProbe.live.sorted())")
            }
        }
        print("\(prefix.isEmpty ? "Movimientos" : "Omitidos"): 13 saltos; máximo construidas/salto \(maximumBuilt), vivas \(maximumLive), salto \(maximumJump) s")
    }
    @MainActor static func main() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zeuve-virtual-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try SQLiteDatabase(url: root.appendingPathComponent("history.sqlite"))
        let settings = try SettingsRepository(database: database)
        let history = OrganizerHistoryService(repository: try HistoryRepository(database: database))
        let model = OrganizerViewModel(coordinator: OperationCoordinator(), settings: settings, history: history)
        let plans = await Task.detached {
            let operations = (0..<60_000).map { index in
                OrganizerMoveOperation(source: root.appendingPathComponent("\(index).pdf"), destination: root.appendingPathComponent("Documentos/PDF/\(index).pdf"), reason: "Prueba", category: "Documentos", formatFolder: "PDF", groupKey: nil, conflict: false, sourceFingerprint: .init(size: 1, modificationTimeNanoseconds: 0))
            }
            let ignored = (0..<60_000).map { OrganizerIgnoredItem(url: root.appendingPathComponent("omitido-\($0).pdf"), reason: "Prueba") }
            return (
                OrganizerPlan(baseFolder: root, operations: operations, ignored: [], options: .init(), subfolderCount: 0),
                OrganizerPlan(baseFolder: root, operations: [], ignored: ignored, options: .init(), subfolderCount: 0)
            )
        }.value
        model.plan = plans.0
        model.selectAll()
        for _ in 0..<20_000 {
            if model.planSummary != nil && !model.selectionGroups.isEmpty { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        precondition(model.planSummary?.files == 60_000)
        var maximumGap = 0.0
        let heartbeat = Task { @MainActor in
            var last = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(10))
                let now = Date(); maximumGap = max(maximumGap, now.timeIntervalSince(last)); last = now
            }
        }
        // Todo es sintético; no se lanza la app ZEUVE ni se accede a originales.
        let renderStarted = Date()
        let host = NSHostingView(rootView: OrganizerView().environmentObject(model))
        let window = NSWindow(contentRect: NSRect(x: -20000, y: 0, width: 1060, height: 1400), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFront(nil)
        try await settle(host)
        let initialTime = Date().timeIntervalSince(renderStarted)
        precondition(initialTime < 1, "Primer renderizado: \(initialTime) s")
        precondition(RenderProbe.built > 0 && RenderProbe.built < 200, "Primer render: construidas \(RenderProbe.built), vivas \(RenderProbe.live.sorted())")
        let outer = scrollViews(host).max { ($0.documentView?.bounds.height ?? 0) < ($1.documentView?.bounds.height ?? 0) }!
        try await exercise(outer, host: host, prefix: "")
        // Selección, filtro que reduce el alto estando al final y recuperación.
        model.toggle(plans.0.operations.last!)
        try await settle(host)
        precondition(!model.selectedIDs.contains(plans.0.operations.last!.id))
        model.searchText = "59999.pdf"
        for _ in 0..<5_000 {
            if model.filteredOperations.count == 1 { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        try await settle(host)
        precondition(model.filteredOperations.count == 1)
        _ = try await jump(outer, fraction: 0, host: host)
        precondition(RenderProbe.live.contains("59999.pdf"))
        model.searchText = ""
        for _ in 0..<5_000 {
            if model.filteredOperations.count == 60_000 { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        try await settle(host)
        // Un viewport distinto debe volver a calcular el rango.
        window.setContentSize(NSSize(width: 720, height: 760))
        try await settle(host)
        _ = try await jump(outer, fraction: 1, host: host)
        precondition(RenderProbe.live.contains("59999.pdf"))
        // El segundo ScrollView es el limitado de omitidos, con el mismo componente.
        model.plan = plans.1
        try await settle(host)
        _ = try await jump(outer, fraction: 1, host: host)
        let ignoredScroll = scrollViews(host).first { $0 !== outer && ($0.documentView?.bounds.height ?? 0) > 1_000_000 }!
        try await exercise(ignoredScroll, host: host, prefix: "omitido-")
        precondition(maximumGap < 1, "Bloqueo del actor principal: \(maximumGap) s")
        heartbeat.cancel()
        window.orderOut(nil)
        print("PASS: renderizado y saltos 60000; primer renderizado \(initialTime) s, pausa máxima \(maximumGap) s")
    }
}
'''
        with tempfile.TemporaryDirectory(prefix="zeuve-organizer-preview-") as directory:
            folder = Path(directory)
            source = folder / "PreviewRegression.swift"
            view_source = folder / "OrganizerPlanView.swift"
            organizer_source = folder / "OrganizerView.swift"
            binary = folder / "regression"
            source.write_text(harness)
            view_source.write_text(preview)
            organizer_source.write_text(organizer)
            compiled = subprocess.run(
                ["swiftc", "-swift-version", "6", "-parse-as-library", "-disable-sandbox",
                 "-module-cache-path", str(folder / "cache"),
                 "-I", str(products), "-I", str(products / "Modules"),
                 "-I", str(ROOT / "Sources/CSQLite"),
                 str(ROOT / "Sources/ZEUVEApp/Organizer/OrganizerViewModel.swift"),
                 str(ROOT / "Sources/ZEUVEApp/Organizer/OrganizerHelp.swift"),
                 str(ROOT / "Sources/ZEUVEApp/Components/ContextualHelp.swift"), str(ROOT / "Sources/ZEUVEApp/Components/ZEUVEColors.swift"),
                 str(ROOT / "Sources/ZEUVEApp/Organizer/OrganizerRecoveryView.swift"),
                 str(organizer_source),
                 str(view_source), str(source), *objects, "-o", str(binary)],
                capture_output=True, text=True, timeout=120,
            )
            self.assertEqual(compiled.returncode, 0, compiled.stderr)
            result = subprocess.run([str(binary)], capture_output=True, text=True, timeout=60)
            self.assertEqual(result.returncode, 0, result.stderr[-5000:])
            self.assertIn("PASS: renderizado", result.stdout)
            print(result.stdout)


    def test_application_exit_decision_is_repeatable_and_keeps_quick_access(self):
        products = ROOT / ".build/debug"
        targets = ["ZEUVEOperations", "ZEUVECore"]
        objects = []
        for target in targets:
            archive = products / f"lib{target}.a"
            if archive.exists():
                objects.append(str(archive))
            else:
                objects.extend(str(path) for path in (products / f"{target}.build").glob("*.swift.o"))
        app_source = (ROOT / "Sources/ZEUVEApp/ZEUVEApp.swift").read_text()
        lifecycle = app_source[app_source.index("@MainActor\nfinal class AppLifecycleDelegate"):app_source.index("private struct ZEUVEWindowContent")]
        harness = r'''
import Foundation
import AppKit
import ZEUVECore
import ZEUVEOperations

@MainActor enum ReplyProbe { static var replies: [Bool] = [] }
@MainActor final class OrganizerStub { var shutdownWarning: String? }
@MainActor final class AppModel {
    let coordinator = OperationCoordinator()
    let organizer = OrganizerStub()
    var shutdowns = 0
    var startupCancelled = false
    var warnOnShutdown = true
    func start() async {
        while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
        startupCancelled = true
    }
    func terminateExternalProcesses() async {
        shutdowns += 1
        await coordinator.beginShutdown()
        if let operation = await coordinator.current() { try? await coordinator.finish(id: operation.id) }
        organizer.shutdownWarning = warnOnShutdown ? "Un archivo sintético sigue en su destino." : nil
    }
}
@MainActor final class DownloaderQuickAccessController {
    static var stops = 0
    init(app: AppModel, openMainWindow: @escaping () -> Void, openSettings: @escaping () -> Void) {}
    func stop() { Self.stops += 1 }
}
@main struct LifecycleRegression {
    @MainActor static func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<5_000 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(1))
        }
        preconditionFailure("No llegó la respuesta de cierre")
    }
    @MainActor static func buttons(_ view: NSView) -> [NSButton] {
        (view as? NSButton).map { [$0] } ?? view.subviews.flatMap { buttons($0) }
    }
    // Como en la app real, el bucle es el de NSApplication. Con «async main» el bucle
    // exterior podía terminar al cerrar una alerta y el arnés salía sin comprobar nada.
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do { try await check(app) } catch { fatalError("\(error)") }
            fflush(stdout)
            exit(0)
        }
        app.run()
        fatalError("El bucle de la aplicación terminó antes que las comprobaciones")
    }
    @MainActor static func check(_ app: NSApplication) async throws {
        let replyMethod = class_getInstanceMethod(NSApplication.self, #selector(NSApplication.reply(toApplicationShouldTerminate:)))!
        let reply: @convention(block) (NSApplication, Bool) -> Void = { _, value in
            MainActor.assumeIsolated { ReplyProbe.replies.append(value) }
        }
        let previous = method_setImplementation(replyMethod, imp_implementationWithBlock(reply))
        defer { method_setImplementation(replyMethod, previous) }
        let model = AppModel()
        let delegate = AppLifecycleDelegate()
        delegate.configure(model: model, openMainWindow: {}, openSettings: {})
        let id = try await model.coordinator.begin(moduleID: "test", name: "Organizando prueba")
        var response = 0
        var alertVisits = 0
        var answered: NSWindow?
        let timer = Timer(timeInterval: 0.02, repeats: true) { _ in
            MainActor.assumeIsolated {
                // Una respuesta por alerta: la modal no termina hasta procesar el evento.
                guard let modal = app.modalWindow, modal !== answered else { return }
                answered = modal
                alertVisits += 1
                // Volver a pedir salir durante la alerta no puede crear otra tarea/alerta.
                precondition(delegate.applicationShouldTerminate(app) == .terminateLater)
                precondition(app.modalWindow === modal)
                if response < 2 {
                    let escape = response == 0
                    let key = escape ? "\u{1b}" : "\r"
                    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                        windowNumber: modal.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
                        isARepeat: false, keyCode: escape ? 53 : 36)!
                    // Por la cola, como una tecla real, y no desde el propio temporizador.
                    app.postEvent(event, atStart: false)
                } else {
                    let title = response == 2 ? "Cancelar y salir" : "Salir"
                    let button = buttons(modal.contentView!).first { $0.title == title }!
                    button.performClick(nil)
                    app.postEvent(NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                        timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)!, atStart: false)
                }
                response += 1
            }
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        precondition(delegate.applicationShouldTerminate(app) == .terminateLater)
        try await wait { ReplyProbe.replies.count == 1 }
        precondition(ReplyProbe.replies == [false])
        precondition(!model.startupCancelled && model.shutdowns == 0 && DownloaderQuickAccessController.stops == 0)
        let afterEscape = await model.coordinator.current()
        precondition(afterEscape?.id == id && afterEscape?.status == .running)
        precondition(delegate.applicationShouldTerminate(app) == .terminateLater)
        try await wait { ReplyProbe.replies.count == 2 }
        precondition(ReplyProbe.replies == [false, false])
        precondition(!model.startupCancelled && DownloaderQuickAccessController.stops == 0)
        precondition(delegate.applicationShouldTerminate(app) == .terminateLater)
        try await wait { ReplyProbe.replies.count == 3 }
        precondition(ReplyProbe.replies == [false, false, true])
        precondition(model.shutdowns == 1 && DownloaderQuickAccessController.stops == 1)
        precondition(alertVisits == 4, "Dos decisiones Seguir, Cancelar y el aviso final de restauración")
        timer.invalidate()
        let idleModel = AppModel()
        idleModel.warnOnShutdown = false
        let idleDelegate = AppLifecycleDelegate()
        idleDelegate.configure(model: idleModel, openMainWindow: {}, openSettings: {})
        precondition(idleDelegate.applicationShouldTerminate(app) == .terminateLater)
        try await wait { ReplyProbe.replies.count == 4 }
        precondition(ReplyProbe.replies.last == true && idleModel.shutdowns == 1)
        precondition(alertVisits == 4, "Sin operación activa no debe mostrarse otra alerta")
        print("PASS: Escape, Retorno, Seguir repetible, acceso rápido conservado y aviso antes de reply true")
    }
}
'''
        with tempfile.TemporaryDirectory(prefix="zeuve-organizer-exit-alert-") as directory:
            folder = Path(directory)
            source = folder / "Lifecycle.swift"
            binary = folder / "regression"
            source.write_text(harness + "\n" + lifecycle)
            compiled = subprocess.run(
                ["swiftc", "-swift-version", "6", "-parse-as-library",
                 "-module-cache-path", str(folder / "cache"),
                 "-I", str(products), "-I", str(products / "Modules"),
                 str(source), *objects, "-o", str(binary)],
                capture_output=True, text=True, timeout=120,
            )
            self.assertEqual(compiled.returncode, 0, compiled.stderr)
            result = subprocess.run([str(binary)], capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stderr[-5000:])
            self.assertIn("PASS: Escape", result.stdout)
            print(result.stdout)


if __name__ == "__main__":
    unittest.main()
