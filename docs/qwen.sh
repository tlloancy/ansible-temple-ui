#!/bin/sh
# Shortcut: install ansible-temple, then run the Qwen playbook.
#   curl -fsSL https://tlloancy.github.io/ansible-temple-ui/qwen.sh | bash
# If the Pages URL is unreachable, this script falls back to
#   https://raw.githubusercontent.com/tlloancy/ansible-temple-ui/main/docs/install.sh
# Same as: install.sh --catalog https://github.com/tlloancy/wp-package-installator-playbooks-two --run qwen-3-8-27b
# Extra options are forwarded to install.sh (--dry-run, --yes, -e KEY=VALUE, ...).
set -eu
BASE="${ANSIBLE_TEMPLE_INSTALL_URL:-https://tlloancy.github.io/ansible-temple-ui/install.sh}"
RAW="${ANSIBLE_TEMPLE_RAW_INSTALL_URL:-https://raw.githubusercontent.com/tlloancy/ansible-temple-ui/main/docs/install.sh}"
HERE=$(CDPATH=; cd -- "$(dirname -- "$0" 2>/dev/null)" && pwd 2>/dev/null) || HERE=""
if [ -n "$HERE" ] && [ -f "$HERE/install.sh" ]; then
  exec bash "$HERE/install.sh" --catalog "https://github.com/tlloancy/wp-package-installator-playbooks-two" --run "qwen-3-8-27b" "$@"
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
bash "$tmp" --catalog "https://github.com/tlloancy/wp-package-installator-playbooks-two" --run "qwen-3-8-27b" "$@"
