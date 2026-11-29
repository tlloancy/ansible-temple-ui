#!/bin/sh
# Shortcut: install ansible-temple, then run the Qwen playbook.
#   curl -fsSL @BASE_URL@/qwen.sh | bash
# If the Pages URL is unreachable, this script falls back to
#   @RAW_BASE@/install.sh
# Same as: install.sh --catalog @SHORTCUT_CATALOG@ --run @SHORTCUT_ID@
# Extra options are forwarded to install.sh (--dry-run, --yes, -e KEY=VALUE, ...).
set -eu
BASE="${ANSIBLE_TEMPLE_INSTALL_URL:-@BASE_URL@/install.sh}"
RAW="${ANSIBLE_TEMPLE_RAW_INSTALL_URL:-@RAW_BASE@/install.sh}"
HERE=$(CDPATH=; cd -- "$(dirname -- "$0" 2>/dev/null)" && pwd 2>/dev/null) || HERE=""
if [ -n "$HERE" ] && [ -f "$HERE/install.sh" ]; then
  exec bash "$HERE/install.sh" --catalog "@SHORTCUT_CATALOG@" --run "@SHORTCUT_ID@" "$@"
fi
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
if ! curl -fsSL "$BASE" -o "$tmp"; then
  if [ "$BASE" != "$RAW" ]; then
    curl -fsSL "$RAW" -o "$tmp"
  else
    exit 1
  fi
fi
bash "$tmp" --catalog "@SHORTCUT_CATALOG@" --run "@SHORTCUT_ID@" "$@"
