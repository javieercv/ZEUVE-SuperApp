import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[2] / "Scripts/test_report.py"


class TestReportTests(unittest.TestCase):
    def run_report(self, *logs):
        with tempfile.TemporaryDirectory() as folder:
            paths = []
            for index, text in enumerate(logs):
                path = Path(folder) / f"{index}.log"
                path.write_text(text)
                paths.append(str(path))
            result = subprocess.run([sys.executable, str(SCRIPT), *paths], capture_output=True, text=True)
            return result.returncode, result.stdout

    def test_counts_each_test_once_and_separates_skipped(self):
        first = ("Test Case '-[A.B testOne]' started.\nTest Case '-[A.B testOne]' passed (0.1 seconds).\n"
                 "Test Case '-[A.B testTwo]' started.\nTest Case '-[A.B testTwo]' skipped (0.1 seconds).\n"
                 "◇ Test \"Lee un archivo\" started.\n✔ Test \"Lee un archivo\" passed after 0.1 seconds.\n"
                 "◇ Test cases(value:) started.\n✔ Test cases(value:) with 2 test cases passed after 0.1 seconds.\n"
                 "➜ Test native() skipped: \"Requiere fixture\"\n✔ Test run with 2 tests in 1 suite passed after 0.1 seconds.\n")
        code, output = self.run_report(first, first, "Ran 5 tests in 1.0s\n\nOK (skipped=2)\n")
        self.assertEqual(code, 0, output)
        self.assertIn("XCTest: 2 pruebas; 1 superadas, 0 fallidas, 1 omitidas", output)
        self.assertIn("Swift Testing: 3 pruebas; 2 superadas, 0 fallidas, 1 omitidas", output)
        self.assertIn("Python: 5 pruebas; 3 superadas, 0 fallidas, 2 omitidas", output)

    def test_failures_and_truncated_logs_return_an_error(self):
        passed = "Test Case '-[A.B testOne]' passed (0.1 seconds).\n"
        for log in [
            passed + "Test Case '-[A.B testOne]' failed (0.1 seconds).\n",
            passed + "Test Case '-[A.B testCrash]' started.\n",
            "✘ Test \"Lee un archivo\" failed after 0.1 seconds with 1 issue.\n",
            "Ran 3 tests in 1.0s\n\nFAILED (failures=1, errors=1)\n",
            "Ran 3 tests in 1.0s\n",
            "error: no se pudo compilar\n",
        ]:
            with self.subTest(log=log):
                self.assertEqual(self.run_report(log)[0], 1)


if __name__ == "__main__":
    unittest.main()
