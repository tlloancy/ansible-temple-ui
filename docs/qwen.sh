#!/bin/sh
# Shortcut: install ansible-temple, then run the Qwen playbook.
#   curl -fsSL https://tlloancy.github.io/ansible-temple-ui/qwen.sh | bash
# Same as: install.sh --catalog https://github.com/tlloancy/wp-package-installator-playbooks-two --run qwen-3-8-27b
# Extra options are forwarded to install.sh (--dry-run, --yes, -e KEY=VALUE, ...).
set -eu
BASE="${ANSIBLE_TEMPLE_INSTALL_URL:-https://tlloancy.github.io/ansible-temple-ui/install.sh}"
HERE=$(CDPATH=; cd -- "$(dirname -- "$0" 2>/dev/null)" && pwd 2>/dev/null) || HERE=""
if [ -n "$HERE" ] && [ -f "$HERE/install.sh" ]; then
  exec bash "$HERE/install.sh" --catalog "https://github.com/tlloancy/wp-package-installator-playbooks-two" --run "qwen-3-8-27b" "$@"
fi
curl -fsSL "$BASE" | bash -s -- --catalog "https://github.com/tlloancy/wp-package-installator-playbooks-two" --run "qwen-3-8-27b" "$@"
