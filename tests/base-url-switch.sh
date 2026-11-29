#!/usr/bin/env bash
# Changing the single BASE_URL line in config.py and rebuilding must move every link.
set -uo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/ui"
cp -r "$HERE/build.py" "$HERE/config.py" "$HERE/src" "$HERE/docs" "$TMP/ui/"
sed -i 's#^BASE_URL = .*#BASE_URL = "https://elestranobaron.github.io/ansible-temple-ui"#' "$TMP/ui/config.py"
( cd "$TMP/ui" && python3 build.py --offline ) || exit 1
fail=0
if grep -rq "tlloancy.github.io" "$TMP/ui/docs"; then echo "FAIL  old base URL still present"; grep -rn "tlloancy.github.io" "$TMP/ui/docs" | head -3; fail=1; else echo "PASS  no trace of the old base URL in docs/"; fi
grep -q "curl -fsSL https://elestranobaron.github.io/ansible-temple-ui/install.sh" "$TMP/ui/docs/index.html" && echo "PASS  page commands use the new base URL" || { echo "FAIL  page commands"; fail=1; }
grep -q "https://github.com/elestranobaron/ansible-temple-ui" "$TMP/ui/docs/index.html" && echo "PASS  source link follows the account" || { echo "FAIL  source link"; fail=1; }
grep -q "elestranobaron.github.io/ansible-temple-ui/install.sh" "$TMP/ui/docs/qwen.sh" && echo "PASS  qwen.sh follows the base URL" || { echo "FAIL  qwen.sh"; fail=1; }
grep -q "https://github.com/elestranobaron/ansible-temple-ui" "$TMP/ui/docs/install.sh" && echo "PASS  install.sh default UI repo follows the account" || { echo "FAIL  install.sh UI repo"; fail=1; }
grep -q "raw.githubusercontent.com/elestranobaron/ansible-temple-ui/main/docs" "$TMP/ui/docs/qwen.sh" && echo "PASS  qwen.sh raw fallback follows the account" || { echo "FAIL  qwen.sh raw fallback"; fail=1; }
exit $fail
