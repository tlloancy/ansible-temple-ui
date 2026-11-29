#!/usr/bin/env bash
# Chained command, end to end, without deploying anything:
#   1. docs/install.sh installs the vendored ansible-temple/ copy of this repo
#      into a throw-away HOME (no package installs);
#   2. ansible-temple CATALOG --run ID --dry-run --yes  = ansible-playbook --check.
# Usage: tests/chain-dry-run.sh [ansible-bin-dir]
# Env:   CATALOG_URL (default playbooks-two), SERVICE_ID (default qwen-3-5-9b)
set -uo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
ANSIBLE_BIN="${1:-}"
CATALOG_URL="${CATALOG_URL:-https://github.com/tlloancy/wp-package-installator-playbooks-two}"
SERVICE_ID="${SERVICE_ID:-qwen-3-5-9b}"
VENDOR="$HERE/ansible-temple"
pass=0; fail=0
check() { if [ "$2" = 0 ]; then pass=$((pass+1)); printf 'PASS  %s\n' "$1"; else fail=$((fail+1)); printf 'FAIL  %s\n' "$1"; fi; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

[ -x "$VENDOR/ansible-temple" ]; check "vendored ansible-temple/ is present" $?
grep -q -- '--run' "$VENDOR/ansible-temple"; check "vendored copy has --run" $?
[ -f "$VENDOR/COPYING" ] && [ -f "$VENDOR/UPSTREAM.md" ]; check "vendored copy keeps COPYING and UPSTREAM.md" $?
grep -q '19f6ce4' "$VENDOR/UPSTREAM.md"; check "UPSTREAM.md notes commit 19f6ce4" $?
[ ! -e "$VENDOR/.git" ]; check "vendored copy has no nested .git" $?

export HOME="$TMP/home"; mkdir -p "$HOME"
export LANG=C.UTF-8 LC_ALL=C.UTF-8
PATHX="${ANSIBLE_BIN:+$ANSIBLE_BIN:}$PATH"

out="$(PATH="$PATHX" bash "$HERE/docs/install.sh" --skip-deps --yes --no-run --catalog "$CATALOG_URL" --run "$SERVICE_ID" 2>&1)"; rc=$?
echo "$out" | tail -n 8
[ $rc = 0 ]; check "install.sh installs the vendored ansible-temple (--no-run)" $?
echo "$out" | grep -q "copy shipped with this repository"; check "plan uses the vendored copy (not elestranobaron main)" $?
! echo "$out" | grep -q "elestranobaron/ansible-temple.git"; check "  ...and does not clone upstream by default" $?
"$HOME/.local/bin/ansible-temple" --help | grep -q -- '--run'; check "installed ansible-temple has --run" $?

out="$(PATH="$PATHX" "$HOME/.local/bin/ansible-temple" "$CATALOG_URL" --run "$SERVICE_ID" --dry-run --yes 2>&1)"; rc=$?
echo "$out" | head -n 40
echo "(exit code of the --check run: $rc)"
echo "$out" | grep -q "service: $SERVICE_ID"; check "plan names the service ($SERVICE_ID)" $?
echo "$out" | grep -q "dry-run: ansible-playbook --check"; check "dry-run announced" $?
echo "$out" | grep -q "PLAY \\["; check "ansible-playbook --check really started" $?
echo "$out" | grep -qE "ok=[0-9]+ +changed=0"; check "check mode changed nothing (changed=0)" $?
[ ! -f "$HOME/.local/state/ansible-temple/deployments.json" ]; check "no deployment recorded by a dry-run" $?

# the published one-liner itself, served from docs/ on localhost: plan only
PORT=$((20000 + RANDOM % 20000))
python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$HERE/docs" >/dev/null 2>&1 &
SRV=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do curl -fsS -o /dev/null "http://127.0.0.1:$PORT/qwen.sh" 2>/dev/null && break; sleep 0.3; done
out="$(PATH="$PATHX" ANSIBLE_TEMPLE_INSTALL_URL="http://127.0.0.1:$PORT/install.sh" bash -c "curl -fsSL http://127.0.0.1:$PORT/qwen.sh | bash -s -- --dry-run --skip-deps" 2>&1)"; rc=$?
kill "$SRV" 2>/dev/null
[ $rc = 0 ] && echo "$out" | grep -q "ansible-temple $CATALOG_URL --run qwen-3-8-27b --yes"; check "curl qwen.sh | bash -s -- --dry-run prints the chained 27B plan" $?
echo "$out" | grep -q "Dry-run: nothing was changed"; check "  ...and changes nothing" $?
# piped install.sh has no sibling tree, so the plan should name the UI repo (or its tarball)
echo "$out" | grep -qE "tlloancy/ansible-temple-ui|copy shipped with this repository"; check "piped qwen.sh plan targets this repository, not elestranobaron main" $?

echo; echo "passed: $pass  failed: $fail"
[ "$fail" = 0 ]
