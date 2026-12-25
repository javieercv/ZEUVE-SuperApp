"""Compila el ViewModel real y ejecuta su cierre con los servicios de SwiftPM."""

import platform
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


@unittest.skipUnless(platform.system() == "Darwin", "Requiere SwiftUI de macOS")
class ChatShutdownLifecycleTests(unittest.TestCase):
    def test_shutdown_waits_for_analysis_and_removes_open_session(self):
        products = ROOT / ".build/debug"
        targets = ["ChatAnalyzerModule", "ZEUVEStorage", "ZEUVEOperations", "ZEUVECore"]
        objects = []
        for target in targets:
            archive = products / f"lib{target}.a"
            if archive.exists():
                objects.append(str(archive))
            else:
                objects.extend(str(path) for path in (products / f"{target}.build").glob("*.swift.o"))
        self.assertTrue(objects, "Ejecutar swift test antes del harness del ViewModel")
        harness = r'''
import Foundation
import ChatAnalyzerModule
import ZEUVECore
import ZEUVEOperations

@main
struct ShutdownRegression {
    @MainActor
    static func main() async throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appendingPathComponent("zeuve-shutdown-" + UUID().uuidString)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: root) }
        let text = root.appendingPathComponent("synthetic.txt")
        try Data("[7/2/25, 10:00] Ana: Mensaje sintético\n".utf8).write(to: text)
        let base = root.appendingPathComponent("workspaces")
        let coordinator = OperationCoordinator()
        let model = ChatAnalyzerViewModel(coordinator: coordinator, storage: nil, logger: nil, workspaceBaseDirectory: base)
        model.inputs = [ChatInput(url: text, kind: .whatsappText, estimatedPlatform: .whatsapp, fingerprint: try FileFingerprintSnapshot.read(text))]
        model.analyze()
        for _ in 0..<5_000 {
            if !model.isAnalyzing { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        guard let session = model.session else { fatalError("No se abrió la sesión: \(model.errorMessage ?? "sin error")") }
        // Hasta tener cifras, la vista debe saber que se está calculando y no mostrar «Sin datos».
        for _ in 0..<5_000 where model.messageCount == 0 {
            precondition(model.isUpdatingStatistics, "Resultados vacíos sin indicar que se calculan")
            try await Task.sleep(for: .milliseconds(1))
        }
        precondition(model.messageCount == 1)
        let workspace = session.temporaryDirectory
        precondition(fileManager.fileExists(atPath: workspace.path))
        // Cancelar una operación ya terminada conserva los resultados.
        model.cancel()
        try await Task.sleep(for: .milliseconds(10))
        precondition(model.session != nil && fileManager.fileExists(atPath: workspace.path))
        // Arrancar estadísticas y sustituirlas deja también trabajo cancelado pendiente.
        model.selectedSection = .words
        model.filter = ChatFilter()
        await model.cancelAndWait()
        precondition(model.session == nil && !model.isAnalyzing)
        precondition(!fileManager.fileExists(atPath: workspace.path))
        precondition(try fileManager.contentsOfDirectory(atPath: base.path).isEmpty)
        await model.cancelAndWait()
        let current = await coordinator.current()
        precondition(current == nil)

        // Un análisis que ya ha creado su workspace debe terminar y limpiarlo.
        let large = root.appendingPathComponent("large.txt")
        var data = Data()
        for index in 0..<100_000 {
            data.append(Data("[7/2/25, 10:00] Ana: Mensaje sintético \(index)\n".utf8))
        }
        try data.write(to: large)
        let activeBase = root.appendingPathComponent("active-workspaces")
        let activeCoordinator = OperationCoordinator()
        let active = ChatAnalyzerViewModel(coordinator: activeCoordinator, storage: nil, logger: nil, workspaceBaseDirectory: activeBase)
        active.inputs = [ChatInput(url: large, kind: .whatsappText, estimatedPlatform: .whatsapp, fingerprint: try FileFingerprintSnapshot.read(large))]
        active.analyze()
        var started = false
        for _ in 0..<5_000 {
            if let children = try? fileManager.contentsOfDirectory(atPath: activeBase.path), !children.isEmpty {
                started = true
                break
            }
            if !active.isAnalyzing { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        precondition(started && active.isAnalyzing, "El análisis debe seguir en curso al pedir salida")
        await active.cancelAndWait()
        precondition(active.session == nil && !active.isAnalyzing)
        precondition(try fileManager.contentsOfDirectory(atPath: activeBase.path).isEmpty)
        let activeOperation = await activeCoordinator.current()
        precondition(activeOperation == nil)
        // Ninguna finalización tardía puede recrear una sesión después de salir.
        try await Task.sleep(for: .milliseconds(50))
        precondition(active.session == nil)
        precondition(try fileManager.contentsOfDirectory(atPath: activeBase.path).isEmpty)
        active.analyze()
        precondition(!active.isAnalyzing)
        print("PASS: sesión abierta, cancel normal, estadísticas, análisis en curso y cierre idempotente")
    }
}
'''
        # precondition usa una autoclosure que no puede lanzar.
        harness = harness.replace(
            "precondition(try fileManager.contentsOfDirectory(atPath: base.path).isEmpty)",
            "let remaining = try fileManager.contentsOfDirectory(atPath: base.path); precondition(remaining.isEmpty)",
        ).replace(
            "precondition(try fileManager.contentsOfDirectory(atPath: activeBase.path).isEmpty)",
            "precondition((try? fileManager.contentsOfDirectory(atPath: activeBase.path).isEmpty) == true)",
        )
        with tempfile.TemporaryDirectory(prefix="zeuve-chat-shutdown-") as directory:
            folder = Path(directory)
            source = folder / "Regression.swift"
            binary = folder / "regression"
            source.write_text(harness)
            compiled = subprocess.run(
                ["swiftc", "-swift-version", "6", "-parse-as-library",
                 "-module-cache-path", str(folder / "cache"),
                 "-I", str(products), "-I", str(products / "Modules"),
                 "-I", str(ROOT / "Sources/CSQLite"),
                 "-I", str(ROOT / "Sources/CLibArchive"),
                 str(ROOT / "Sources/ZEUVEApp/ChatAnalyzer/ChatAnalyzerViewModel.swift"),
                 str(source), *objects, "-o", str(binary)],
                capture_output=True, text=True, timeout=120,
            )
            self.assertEqual(compiled.returncode, 0, compiled.stderr)
            result = subprocess.run([str(binary)], capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stderr[-4000:])
            self.assertIn("PASS: sesión abierta", result.stdout)


if __name__ == "__main__":
    unittest.main()
