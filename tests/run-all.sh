#!/usr/bin/env bash
# Everything, in order. Usage: tests/run-all.sh [ansible-bin-dir]
set -u
HERE="$(cd "$(dirname "$0")/.." && pwd)"
BIN="${1:-}"
rc=0
shellcheck "$HERE/src/install.sh" "$HERE/docs/install.sh" "$HERE/docs/qwen.sh" "$HERE/src/qwen.sh" 2>/dev/null; echo "shellcheck: $?"
for t in test-install.sh chain-dry-run.sh base-url-switch.sh; do echo "=== $t"; bash "$HERE/tests/$t" $BIN || rc=1; done
echo "=== page-test.py"; python3 "$HERE/tests/page-test.py" || rc=1
echo "=== page-en.py"; python3 "$HERE/tests/page-en.py" || rc=1
exit $rc
