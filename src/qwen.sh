#!/bin/sh
# Shortcut: install ansible-temple, then run the Qwen playbook.
#   curl -fsSL @BASE_URL@/qwen.sh | bash
# Same as: install.sh --catalog @SHORTCUT_CATALOG@ --run @SHORTCUT_ID@
# Extra options are forwarded to install.sh (--dry-run, --yes, -e KEY=VALUE, ...).
set -eu
BASE="${ANSIBLE_TEMPLE_INSTALL_URL:-@BASE_URL@/install.sh}"
HERE=$(CDPATH=; cd -- "$(dirname -- "$0" 2>/dev/null)" && pwd 2>/dev/null) || HERE=""
if [ -n "$HERE" ] && [ -f "$HERE/install.sh" ]; then
  exec bash "$HERE/install.sh" --catalog "@SHORTCUT_CATALOG@" --run "@SHORTCUT_ID@" "$@"
fi
curl -fsSL "$BASE" | bash -s -- --catalog "@SHORTCUT_CATALOG@" --run "@SHORTCUT_ID@" "$@"
