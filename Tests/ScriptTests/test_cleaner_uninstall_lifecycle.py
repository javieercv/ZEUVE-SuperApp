"""Compila el ViewModel real del Limpiador y comprueba que analizar una app no bloquea la interfaz."""

import os
import platform
import plistlib
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]

HARNESS = r'''
import Foundation
import CleanerModule
import ZEUVECore
import ZEUVEOperations
import ZEUVEStorage

@main
struct CleanerRegression {
    @MainActor
    static func main() async throws {
        let app = URL(fileURLWithPath: CommandLine.arguments[1]), data = URL(fileURLWithPath: CommandLine.arguments[2])
        let coordinator = OperationCoordinator()
        let storage = try StorageContainer(databaseURL: data.appendingPathComponent("db.sqlite"))
        let model = CleanerViewModel(coordinator: coordinator, storage: storage)

        // El hilo principal debe seguir atendiendo la ventana durante todo el análisis.
        var longestGap = 0.0, ticks = 0, last = Date()
        let heartbeat = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(5))
                longestGap = max(longestGap, Date().timeIntervalSince(last)); last = Date(); ticks += 1
            }
        }
        let started = Date()
        await model.analyzeDroppedApplication(app)
        let duration = Date().timeIntervalSince(started)
        heartbeat.cancel()
        precondition(model.errorMessage == nil, model.errorMessage ?? "")
        let analysis = model.uninstallAnalysis!
        precondition(analysis.application.identity.bundleID == "qa.zeuve.ficticia")
        precondition(analysis.application.logicalSize! >= 6_000)
        precondition(ticks > 3, "La interfaz no tuvo turno")
        precondition(longestGap < max(0.25, duration / 2), "Bloqueo de \(longestGap) s sobre \(duration) s")
        precondition(!model.isBusy)

        // Cancelar conserva el análisis anterior y libera el coordinador.
        let task = Task { @MainActor in await model.analyzeDroppedApplication(app) }
        while await coordinator.current() == nil { await Task.yield() }
        precondition(model.isBusy)
        await model.analyzeDroppedApplication(URL(fileURLWithPath: "/no/existe.app"))
        precondition(model.errorMessage == nil, "Un segundo análisis no puede solaparse")
        model.cancel()
        await task.value
        precondition(model.resultMessage == "Análisis de la aplicación cancelado.", model.resultMessage ?? "sin mensaje")
        precondition(model.uninstallAnalysis?.application.id == analysis.application.id && !model.isBusy)
        let current = await coordinator.current()
        precondition(current == nil)

        await model.analyzeDroppedApplication(data)
        precondition(model.errorMessage == "El elemento soltado no es un bundle .app válido.")
        print("PASS: análisis \(duration) s, mayor pausa \(longestGap) s")
    }
}
'''


@unittest.skipUnless(platform.system() == "Darwin", "Requiere SwiftUI de macOS")
class CleanerUninstallLifecycleTests(unittest.TestCase):
    def test_uninstall_analysis_runs_off_the_main_thread_and_can_be_cancelled(self):
        products = ROOT / ".build/debug"
        objects = []
        for target in ["CleanerModule", "ZEUVEStorage", "ZEUVEOperations", "ZEUVECore"]:
            archive = products / f"lib{target}.a"
            objects.extend([str(archive)] if archive.exists() else map(str, (products / f"{target}.build").glob("*.swift.o")))
        self.assertTrue(objects, "Ejecutar swift test antes del harness del ViewModel")
        with tempfile.TemporaryDirectory(prefix="zeuve-cleaner-") as directory:
            folder = Path(directory).resolve()
            app, home, data = folder / "Ficticia.app", folder / "home", folder / "data"
            for path in (app / "Contents/Resources", home / "Library", data):
                path.mkdir(parents=True)
            (app / "Contents/Info.plist").write_bytes(plistlib.dumps(
                {"CFBundleIdentifier": "qa.zeuve.ficticia", "CFBundleName": "Ficticia", "CFBundlePackageType": "APPL"}))
            for index in range(6_000):
                (app / f"Contents/Resources/{index}").write_bytes(b"x")
            source, binary = folder / "Flow.swift", folder / "flow"
            source.write_text(HARNESS)
            compiled = subprocess.run(
                ["swiftc", "-swift-version", "6", "-parse-as-library", "-module-cache-path", str(folder / "cache"),
                 "-I", str(products), "-I", str(products / "Modules"), "-I", str(ROOT / "Sources/CSQLite"),
                 str(ROOT / "Sources/ZEUVEApp/Cleaner/CleanerViewModel.swift"), str(source), *objects, "-o", str(binary)],
                capture_output=True, text=True, timeout=120)
            self.assertEqual(compiled.returncode, 0, compiled.stderr)
            # Carpeta de usuario ficticia: la prueba no mira datos reales.
            environment = {**os.environ, "CFFIXED_USER_HOME": str(home), "HOME": str(home), "ZEUVE_DATA_DIR": str(data)}
            result = subprocess.run([str(binary), str(app), str(data)], env=environment, capture_output=True, text=True, timeout=60)
            self.assertEqual(result.returncode, 0, result.stderr[-3000:])
            self.assertIn("PASS: análisis", result.stdout)
            print(result.stdout.strip())


if __name__ == "__main__":
    unittest.main()
