#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
SWIFT_JOBS="${ZEUVE_SWIFT_JOBS:-1}"
LOGS="$(mktemp -d -t zeuve-tests)"
trap 'rm -rf "$LOGS"' EXIT
swift test --jobs "$SWIFT_JOBS" 2>&1 | tee "$LOGS/swift.log"
python3 -m unittest discover -s Tests/ScriptTests -p 'test_*.py' -v 2>&1 | tee "$LOGS/python.log"
python3 Scripts/test_report.py "$LOGS/swift.log" "$LOGS/python.log"
