"""Recuperación y Deshacer con el OrganizerViewModel real y un proceso matado de verdad."""

import platform
import signal
import subprocess
import tempfile
import unittest
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HARNESS = r'''
import Foundation
import OrganizerModule
import ZEUVECore
import ZEUVEStorage
import ZEUVEOperations

@main struct RecoveryFlow {
    @MainActor static func wait(_ message: String, _ condition: () -> Bool) async throws {
        for _ in 0..<20_000 { if condition() { return }; try await Task.sleep(for: .milliseconds(1)) }
        fatalError("No se alcanzó: " + message)
    }
    static func organized(_ folder: URL) -> Int {
        FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)!
            .filter { ($0 as! URL).pathExtension == "pdf" && ($0 as! URL).deletingLastPathComponent().lastPathComponent != folder.lastPathComponent }.count
    }
    @MainActor static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let database = try SQLiteDatabase(url: root.appendingPathComponent("a.sqlite"))
        let repository = try HistoryRepository(database: database)
        let history = OrganizerHistoryService(repository: repository)
        let model = OrganizerViewModel(coordinator: OperationCoordinator(), settings: try SettingsRepository(database: database), history: history)
        let fm = FileManager.default
        model.setFolder(root)
        let first = root.appendingPathComponent("uno"), second = root.appendingPathComponent("dos")

        // Abrir solo avisa: ningún archivo cambia de sitio.
        precondition(organized(first) == 5 && organized(second) == 5)
        await model.loadRecoveries(prompt: true)
        precondition(model.pendingRecoveries.count == 2 && model.recoveryPrompt != nil)
        precondition(organized(first) == 5 && organized(second) == 5)
        let one = model.pendingRecoveries.first { $0.baseFolder.lastPathComponent == "uno" }!
        let two = model.pendingRecoveries.first { $0.baseFolder.lastPathComponent == "dos" }!
        precondition(one.moved == 5 && one.inSource == 15 && one.conflicts == 0, one.headline)

        // Un conflicto no se sobrescribe, se explica y conserva el aviso; al resolverlo se cierra.
        let blocked = one.files.first { $0.state == .restorable }!.item.source
        try Data("ajeno".utf8).write(to: blocked)
        model.recover(one)
        try await wait("primera recuperación") { model.completion != nil && model.canRetry }
        precondition(model.completion!.issues.count == 1 && model.completion!.issues[0].name == blocked.lastPathComponent)
        precondition(try! String(contentsOf: blocked, encoding: .utf8) == "ajeno")
        precondition(model.pendingRecoveries.contains { $0.id == one.id })
        try fm.moveItem(at: blocked, to: root.appendingPathComponent("ajeno.txt"))
        model.completion = nil
        // La revisión mira el disco al abrirse, no lo que se vio la última vez.
        let stale = model.pendingRecoveries.first { $0.id == one.id }!
        precondition(stale.moved == 0 && stale.conflicts == 1, stale.headline)
        await model.reviewRecovery(stale)
        precondition(model.reviewedRecovery?.moved == 1 && model.reviewedRecovery?.conflicts == 0)
        model.recover(model.reviewedRecovery!)
        try await wait("segunda recuperación") { model.completion != nil && model.canRetry }
        precondition(model.completion!.issues.isEmpty && organized(first) == 0)
        precondition(!model.pendingRecoveries.contains { $0.id == one.id })

        // Dejar como está no mueve nada y pasa a ser deshacible desde el Historial.
        model.completion = nil
        model.keepRecovery(two)
        try await wait("conservar") { model.completion != nil && model.canRetry }
        precondition(organized(second) == 5 && model.pendingRecoveries.isEmpty)
        precondition(model.completion!.undoRecordID == two.id)
        precondition(try! repository.record(id: two.id)!.undoAvailable)

        // Deshacer por identificador: parcial, lista completa, reintento y aviso de cambio al Historial.
        let revision = model.historyRevision
        let conflict = two.files.first { $0.state == .restorable }!.item.source
        try Data("ajeno".utf8).write(to: conflict)
        model.completion = nil
        model.undo(recordID: two.id)
        try await wait("deshacer parcial") { model.completion != nil && model.canRetry }
        precondition(model.completion!.issues.count == 1 && model.completion!.undoRecordID == two.id)
        precondition(model.historyRevision > revision)
        model.showIssues(recordID: two.id)
        try await wait("lista de pendientes") { model.issueList != nil }
        precondition(model.issueList!.issues.map(\.name) == [conflict.lastPathComponent])
        try repository.deleteResolved()
        precondition(try! repository.record(id: two.id) != nil, "Lo pendiente no se borra")
        try fm.moveItem(at: conflict, to: root.appendingPathComponent("ajeno2.txt"))
        model.undoCompletion(recordID: two.id)
        try await wait("reintento") { model.completion != nil && model.canRetry }
        precondition(model.completion!.issues.isEmpty && model.completion!.undoRecordID == nil && organized(second) == 0)
        try repository.deleteResolved()
        precondition(try! repository.record(id: two.id) == nil, "Lo resuelto se borra")
        precondition(model.errorMessage == nil && model.warningMessage == nil)
        print("PASS: recuperación, conservación, Deshacer reintentable y borrado")
    }
}
// canPlan solo es verdadero cuando la tarea anterior ha terminado del todo.
extension OrganizerViewModel { var canRetry: Bool { canPlan } }
'''


@unittest.skipUnless(platform.system() == "Darwin", "Requiere macOS")
class OrganizerRecoveryFlowTests(unittest.TestCase):
    def test_recovery_keep_undo_and_retry(self):
        products = ROOT / ".build/debug"
        objects = []
        for target in ["OrganizerModule", "ZEUVEStorage", "ZEUVEOperations", "ZEUVECore"]:
            archive = products / f"lib{target}.a"
            objects += [str(archive)] if archive.exists() else [str(p) for p in (products / f"{target}.build").glob("*.swift.o")]
        self.assertTrue(objects, "Ejecutar swift build antes del arnés")
        with tempfile.TemporaryDirectory(prefix="zeuve-organizer-recovery-") as directory:
            folder = Path(directory).resolve()
            for name in ["uno", "dos"]:
                (folder / name).mkdir()
                for index in range(20):
                    (folder / name / f"{index}.pdf").write_text(f"{name}-{index}")
                process = subprocess.Popen(
                    [str(products / "OrganizerCrashHelper"), "organize", str(folder / "a.sqlite"), str(folder / name), str(uuid.uuid4()), "move5"],
                    stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
                self.assertEqual(process.stdout.readline(), "READY move5\n")
                process.send_signal(signal.SIGKILL)
                process.communicate()
            source, binary = folder / "Flow.swift", folder / "flow"
            source.write_text(HARNESS)
            compiled = subprocess.run(
                ["swiftc", "-swift-version", "6", "-parse-as-library", "-module-cache-path", str(folder / "cache"),
                 "-I", str(products), "-I", str(products / "Modules"), "-I", str(ROOT / "Sources/CSQLite"),
                 str(ROOT / "Sources/ZEUVEApp/Organizer/OrganizerViewModel.swift"), str(source), *objects, "-o", str(binary)],
                capture_output=True, text=True, timeout=120)
            self.assertEqual(compiled.returncode, 0, compiled.stderr)
            result = subprocess.run([str(binary), str(folder)], capture_output=True, text=True, timeout=60)
            self.assertEqual(result.returncode, 0, result.stderr[-3000:])
            self.assertIn("PASS: recuperación", result.stdout)


if __name__ == "__main__":
    unittest.main()
