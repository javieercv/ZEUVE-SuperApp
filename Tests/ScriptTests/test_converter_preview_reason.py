"""Compila el ViewModel real del Conversor y comprueba que una selección imposible explica el motivo."""

import os
import platform
import struct
import subprocess
import tempfile
import unittest
import zlib
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]

HARNESS = r'''
import Foundation
import UniversalConverterModule
import ZEUVECore
import ZEUVEOperations

@main
struct ConverterPreviewRegression {
    @MainActor
    static func wait(_ message: String, _ condition: @MainActor () -> Bool) async throws {
        for _ in 0..<1_000 { if condition() { return }; try await Task.sleep(for: .milliseconds(5)) }
        fatalError(message)
    }

    @MainActor
    static func main() async throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        let model = UniversalConverterViewModel(coordinator: OperationCoordinator(), storage: nil, logger: nil)
        model.outputFolder = folder.appendingPathComponent("salida")
        model.addURLs([folder.appendingPathComponent("texto.csv"), folder.appendingPathComponent("imagen.png")])
        try await wait("Sin motivo: la vista previa esperaría sin fin") { model.planBlockReason != nil }
        precondition(model.planBlockReason!.contains("categorías diferentes"), model.planBlockReason!)
        precondition(model.plan == nil && !model.canExecute && model.errorMessage == nil)

        // Al retirar el archivo incompatible la vista previa se prepara y el motivo desaparece.
        model.removeInput(model.inputs.first { $0.relativePath.hasSuffix(".csv") }!)
        try await wait("No se preparó la vista previa: \(model.planBlockReason ?? "sin motivo")") { model.plan != nil }
        precondition(model.planBlockReason == nil && model.canExecute)
        model.clearInputs()
        precondition(model.planBlockReason == nil)
        print("PASS: motivo de la vista previa")
    }
}
'''


def png() -> bytes:
    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 2, 2, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress((b"\0" + b"\xff\0\0" * 2) * 2)) + chunk(b"IEND", b""))


@unittest.skipUnless(platform.system() == "Darwin", "Requiere SwiftUI de macOS")
class ConverterPreviewReasonTests(unittest.TestCase):
    def test_mixed_selection_explains_itself_and_recovers(self):
        products = ROOT / ".build/debug"
        objects = []
        for target in ["UniversalConverterModule", "ZEUVEEngines", "ZEUVEStorage", "ZEUVEOperations", "ZEUVECore", "CZEUVEProcess"]:
            archive = products / f"lib{target}.a"
            objects.extend([str(archive)] if archive.exists() else map(str, (products / f"{target}.build").glob("*.o")))
        self.assertTrue(objects, "Ejecutar swift test antes del harness del ViewModel")
        with tempfile.TemporaryDirectory(prefix="zeuve-converter-") as directory:
            folder = Path(directory).resolve()
            (folder / "salida").mkdir()
            (folder / "texto.csv").write_text("a,b\n1,2\n")
            (folder / "imagen.png").write_bytes(png())
            source, binary = folder / "Flow.swift", folder / "flow"
            source.write_text(HARNESS)
            compiled = subprocess.run(
                ["swiftc", "-swift-version", "6", "-parse-as-library", "-module-cache-path", str(folder / "cache"),
                 "-I", str(products), "-I", str(products / "Modules"), "-I", str(ROOT / "Sources/CSQLite"),
                 "-I", str(ROOT / "Sources/CLibArchive"), "-I", str(ROOT / "Sources/CZEUVEProcess"),
                 str(ROOT / "Sources/ZEUVEApp/UniversalConverter/UniversalConverterViewModel.swift"),
                 str(source), *objects, "-larchive", "-o", str(binary)],
                capture_output=True, text=True, timeout=120)
            self.assertEqual(compiled.returncode, 0, compiled.stderr[-4000:])
            environment = {**os.environ, "CFFIXED_USER_HOME": str(folder), "HOME": str(folder), "ZEUVE_DATA_DIR": str(folder / "data")}
            result = subprocess.run([str(binary), str(folder)], env=environment, capture_output=True, text=True, timeout=60)
            self.assertEqual(result.returncode, 0, result.stderr[-3000:])
            self.assertIn("PASS: motivo de la vista previa", result.stdout)


if __name__ == "__main__":
    unittest.main()
