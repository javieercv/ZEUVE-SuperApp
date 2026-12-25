#!/usr/bin/env python3
"""Cuenta los resultados reales de los registros de pruebas.

Uso: python3 Scripts/test_report.py registro.log [otro.log ...]

Admite registros de `swift test` (XCTest y Swift Testing) y de `unittest`.
Cada prueba Swift se cuenta una vez aunque aparezca en varios registros; si
falla en alguno, cuenta como fallida. Termina con código 1 si hay fallos, si un
registro no contiene ninguna prueba o si quedó cortado.
"""

import re
import sys
from pathlib import Path

XCTEST = re.compile(r"^Test Case '(.+?)' (passed|failed|skipped)")
XCTEST_START = re.compile(r"^Test Case '(.+?)' started")
SWIFT_TESTING = re.compile(r"^\S+\s+Test (?!run |case |Suite )(.+?)(?: with \d+ test cases?)? (passed|failed|skipped|started)\b")
UNITTEST = re.compile(r"^Ran (\d+) tests? in ", re.M)
UNITTEST_END = re.compile(r"^(OK|FAILED)(?: \((.*)\))?$", re.M)
RANK = {"started": 0, "skipped": 1, "passed": 2, "failed": 3}


def report(paths):
    swift = {}
    python = {"passed": 0, "failed": 0, "skipped": 0}
    problems = []
    for path in paths:
        text = Path(path).read_text(errors="replace")
        found = False
        for line in text.splitlines():
            for family, pattern in (("XCTest", XCTEST), ("Swift Testing", SWIFT_TESTING)):
                match = pattern.match(line)
                if match:
                    found = True
                    key, state = (family, match[1]), match[2]
                    if RANK[state] >= RANK[swift.get(key, "started")]:
                        swift[key] = state
            match = XCTEST_START.match(line)
            if match:
                swift.setdefault(("XCTest", match[1]), "started")
        runs, ends = UNITTEST.findall(text), UNITTEST_END.findall(text)
        if runs:
            found = True
            if len(runs) != len(ends):
                problems.append(f"{path}: el registro de Python está incompleto")
            values = [dict(re.findall(r"(\w[\w ]*)=(\d+)", detail)) for _, detail in ends]
            total = sum(map(int, runs))
            failed = sum(int(v.get(k, 0)) for v in values for k in ("failures", "errors"))
            skipped = sum(int(v.get("skipped", 0)) for v in values)
            python["failed"] += failed
            python["skipped"] += skipped
            python["passed"] += total - failed - skipped
        if not found:
            problems.append(f"{path}: no contiene ninguna prueba")

    rows = []
    for family in ("XCTest", "Swift Testing"):
        states = [state for (name, _), state in swift.items() if name == family]
        rows.append((family, *(states.count(s) for s in ("passed", "failed", "skipped", "started"))))
    rows.append(("Python", python["passed"], python["failed"], python["skipped"], 0))
    return rows, problems


def main(arguments):
    if not arguments:
        print(__doc__)
        return 2
    rows, problems = report(arguments)
    failed = False
    for name, passed, failures, skipped, unfinished in rows:
        total = passed + failures + skipped + unfinished
        if not total:
            continue
        print(f"{name}: {total} pruebas; {passed} superadas, {failures} fallidas, {skipped} omitidas"
              + (f", {unfinished} sin terminar" if unfinished else ""))
        failed |= failures > 0 or unfinished > 0
    for problem in problems:
        print(f"AVISO: {problem}")
    return 1 if failed or problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
