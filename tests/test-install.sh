#!/usr/bin/env bash
# Tests for docs/install.sh. No root, no network (the default install uses the vendored copy).
# Usage: tests/test-install.sh [path-to-venv-bin-with-ansible-playbook]
# shellcheck disable=SC2319,SC2181
set -uo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$HERE/docs/install.sh"
ANSIBLE_BIN="${1:-}"
pass=0; fail=0
ok()   { pass=$((pass+1)); printf 'PASS  %s\n' "$1"; }
ko()   { fail=$((fail+1)); printf 'FAIL  %s\n' "$1"; }
check() { # name, condition-exit-code
  if [ "$2" = 0 ]; then ok "$1"; else ko "$1"; fi
}
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/home" "$TMP/stub"
SYSPATH="/usr/bin:/bin"
osrel() { printf 'ID=%s\nID_LIKE="%s"\nPRETTY_NAME="%s"\n' "$2" "$3" "$4" > "$TMP/os-$1"; }
osrel debian  debian  ""        "Debian GNU/Linux 13 (trixie)"
osrel ubuntu  ubuntu  debian    "Ubuntu 24.04 LTS"
osrel mint    linuxmint "ubuntu debian" "Linux Mint 22"
osrel fedora  fedora  ""        "Fedora Linux 42"
osrel arch    arch    ""        "Arch Linux"
osrel manjaro manjaro arch      "Manjaro Linux"
osrel suse    opensuse-tumbleweed "opensuse suse" "openSUSE Tumbleweed"
osrel nixos   nixos   ""        "NixOS"
run_script() { # os-name args...
  local os="$1"; shift
  HOME="$TMP/home" LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 PATH="$TMP/stub:$SYSPATH" ANSIBLE_TEMPLE_OS_RELEASE="$TMP/os-$os" bash "$SCRIPT" "$@" 2>&1
}
# stubs: sudo prints what it would run; uname can be overridden
cat > "$TMP/stub/sudo" <<'S'
#!/bin/sh
echo "SUDO-STUB: $*" >> "$STUBLOG"
"$@"
S
chmod +x "$TMP/stub/sudo"
export STUBLOG="$TMP/stub.log"; : > "$STUBLOG"

# 1. dry-run per distro: right package manager, nothing changed
for pair in "debian:apt-get install -y ansible" "ubuntu:apt-get install -y ansible" "mint:apt-get install -y ansible" \
            "fedora:dnf install -y ansible" "arch:pacman -S --needed --noconfirm ansible" "manjaro:pacman -S --needed --noconfirm ansible" \
            "suse:zypper --non-interactive install ansible"; do
  os="${pair%%:*}"; want="${pair#*:}"
  out="$(run_script "$os" --dry-run)"; rc=$?
  echo "$out" | grep -qF -- "$want"; a=$?
  [ ! -e "$TMP/home/.local/share/ansible-temple" ]; b=$?
  [ $rc = 0 ] && [ $a = 0 ] && [ $b = 0 ]; check "dry-run $os -> '$want', nothing written" $?
done

# 2. unsupported distro refused, unless --skip-deps
out="$(run_script nixos --dry-run)"; rc=$?
[ $rc != 0 ] && echo "$out" | grep -q "Unsupported distribution"; check "nixos refused with clear message" $?
out="$(run_script nixos --dry-run --skip-deps)"; rc=$?
[ $rc = 0 ]; check "nixos accepted with --skip-deps" $?

# 3. non-Linux refused (macOS, Windows Git Bash / MSYS / Cygwin, BSD)
for k in Darwin MINGW64_NT-10.0 MSYS_NT-10.0 CYGWIN_NT-10.0 FreeBSD OpenBSD NetBSD; do
  printf '#!/bin/sh\necho %s\n' "$k" > "$TMP/stub/uname"; chmod +x "$TMP/stub/uname"
  out="$(run_script debian --dry-run)"; rc=$?
  [ $rc != 0 ] && echo "$out" | grep -qi "Linux only"; check "$k refused ('Linux only')" $?
done
rm -f "$TMP/stub/uname"

# 3b. WSL: Linux kernel + /proc/version mentions WSL — warn, do not refuse
if unshare --user --map-root-user true >/dev/null 2>&1; then
  # shellcheck disable=SC2016
  out="$(unshare --user --map-root-user --mount env \
    HOME="$TMP/home" LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 \
    PATH="$TMP/stub:$SYSPATH" ANSIBLE_TEMPLE_OS_RELEASE="$TMP/os-debian" \
    SCRIPT="$SCRIPT" FAKE="$TMP/fake-proc-version" \
    bash -c '
      printf "Linux version 5.15.0-microsoft-standard-WSL2 (gcc)\n" > "$FAKE"
      mount --bind "$FAKE" /proc/version
      bash "$SCRIPT" --dry-run
    ' 2>&1)"; rc=$?
  [ $rc = 0 ] && echo "$out" | grep -qi "WSL detected"; check "WSL warns and continues (dry-run)" $?
else
  ok "WSL warn test skipped (no user namespace)"
fi

# 3c. ostree: refused unless --skip-deps or --uninstall
if unshare --user --map-root-user true >/dev/null 2>&1; then
  ostree_run() {
    # shellcheck disable=SC2016
    unshare --user --map-root-user --mount env \
      HOME="$TMP/home" LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 \
      PATH="$TMP/stub:$SYSPATH" ANSIBLE_TEMPLE_OS_RELEASE="$TMP/os-fedora" \
      SCRIPT="$SCRIPT" \
      bash -c 'mount -t tmpfs tmpfs /run && touch /run/ostree-booted && bash "$SCRIPT" "$@"' bash "$@" 2>&1
  }
  out="$(ostree_run --dry-run)"; rc=$?
  [ $rc != 0 ] && echo "$out" | grep -qi "Immutable system"; check "ostree refused without --skip-deps" $?
  out="$(ostree_run --dry-run --skip-deps)"; rc=$?
  [ $rc = 0 ]; check "ostree accepted with --skip-deps --dry-run" $?
  out="$(ostree_run --yes --uninstall --dry-run)"; rc=$?
  [ $rc = 0 ]; check "ostree --uninstall --dry-run allowed" $?
else
  ok "ostree tests skipped (no user namespace)"
fi

# 3d. curl|bash style: script on stdin, flags after --
out="$(HOME="$TMP/home" LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 PATH="$TMP/stub:$SYSPATH" ANSIBLE_TEMPLE_OS_RELEASE="$TMP/os-debian" bash -c "cat \"$SCRIPT\" | bash -s -- --dry-run" 2>&1)"; rc=$?
[ $rc = 0 ] && echo "$out" | grep -q "Dry-run: nothing was changed."; check "cat install.sh | bash -s -- --dry-run (no pty)" $?

# 4. French messages
out="$(HOME="$TMP/home" LANG=fr_FR.UTF-8 LC_ALL=fr_FR.UTF-8 PATH="$TMP/stub:$SYSPATH" ANSIBLE_TEMPLE_OS_RELEASE="$TMP/os-debian" bash "$SCRIPT" --dry-run 2>&1)"
echo "$out" | grep -q "Dry-run : rien n'a été modifié"; check "french output with LANG=fr" $?

# 5. bad option / help
out="$(run_script debian --nope)"; rc=$?
[ $rc != 0 ] && echo "$out" | grep -q "Unknown option"; check "unknown option rejected" $?
out="$(run_script debian --help)"; rc=$?
[ $rc = 0 ] && echo "$out" | grep -q -- "--dry-run"; check "--help works" $?

# 6. no terminal and no --yes -> refuses (setsid = no controlling tty)
out="$(HOME="$TMP/home" LANG=en_US.UTF-8 PATH="$TMP/stub:$SYSPATH" ANSIBLE_TEMPLE_OS_RELEASE="$TMP/os-debian" setsid -w bash "$SCRIPT" --skip-deps --no-run </dev/null 2>&1)"; rc=$?
[ $rc != 0 ] && echo "$out" | grep -q "No terminal"; check "without terminal and without --yes: refuses, changes nothing" $?
[ ! -e "$TMP/home/.local/share/ansible-temple" ]; check "  ...and wrote nothing" $?

# 7. full flow with stubbed package manager (apt-get stub 'installs' ansible-playbook); vendored copy, no GitHub
cat > "$TMP/stub/apt-get" <<'S'
#!/bin/sh
echo "APT-STUB: $*" >> "$STUBLOG"
case "$*" in *install*ansible*) printf '#!/bin/sh\necho ansible-playbook-stub\n' > "$STUBDIR/ansible-playbook"; chmod +x "$STUBDIR/ansible-playbook";; esac
S
chmod +x "$TMP/stub/apt-get"; export STUBDIR="$TMP/stub"
out="$(run_script debian --yes --no-run)"; rc=$?
echo "$out" | tail -n 12
[ $rc = 0 ]; check "full flow (stub apt, vendored copy) exits 0" $?
grep -q "SUDO-STUB: apt-get update" "$STUBLOG" && grep -q "SUDO-STUB: apt-get install -y ansible" "$STUBLOG"; check "sudo used visibly for apt update + install ansible only" $?
grep -q "install -y .*git" "$STUBLOG"; [ $? != 0 ]; check "git/python3 not reinstalled (already present)" $?
[ -L "$TMP/home/.local/bin/ansible-temple" ] && [ -x "$TMP/home/.local/share/ansible-temple/ansible-temple" ]; check "vendored copy + symlink created" $?
"$TMP/home/.local/bin/ansible-temple" --version | grep -q "^ansible-temple 0\."; check "installed command answers --version" $?
echo "$out" | grep -q "not in your PATH"; check "warns when ~/.local/bin is not in PATH" $?

# 8. re-run = update, idempotent
out="$(run_script debian --yes --no-run)"; rc=$?
[ $rc = 0 ]; check "second run (update) exits 0" $?

# 8b. vendored copy includes --run
"$TMP/home/.local/bin/ansible-temple" --help | grep -q -- '--run'; check "vendored ansible-temple has --run" $?
[ -f "$TMP/home/.local/share/ansible-temple/UPSTREAM.md" ] && grep -q 19f6ce4 "$TMP/home/.local/share/ansible-temple/UPSTREAM.md"
check "installed tree keeps the upstream-commit note" $?

# 8c. guard still fires if the installed tree has no --run
mkdir -p "$TMP/fake"
printf '#!/bin/sh\necho "usage: ansible-temple"\n' > "$TMP/fake/ansible-temple"
chmod +x "$TMP/fake/ansible-temple"
out="$(HOME="$TMP/home" LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 PATH="$TMP/stub:$SYSPATH" ANSIBLE_TEMPLE_OS_RELEASE="$TMP/os-debian" ANSIBLE_TEMPLE_VENDOR="$TMP/fake" bash "$SCRIPT" --skip-deps --yes --catalog https://example.invalid/cat --run redis 2>&1)"; rc=$?
[ $rc != 0 ] && echo "$out" | grep -q "has no --run"; check "tree without --run: clear error, no usage crash" $?

# 9. real ansible on PATH if provided: nothing to install, catalogue loader works
if [ -n "$ANSIBLE_BIN" ] && [ -x "$ANSIBLE_BIN/ansible-playbook" ]; then
  : > "$STUBLOG"; rm -rf "$TMP/home/.local" "$TMP/stub/ansible-playbook"
  out="$(HOME="$TMP/home" LANG=en_US.UTF-8 PATH="$TMP/stub:$ANSIBLE_BIN:$SYSPATH" ANSIBLE_TEMPLE_OS_RELEASE="$TMP/os-debian" bash "$SCRIPT" --yes --no-run 2>&1)"; rc=$?
  [ $rc = 0 ] && [ ! -s "$STUBLOG" ]; check "real ansible present: no sudo, no package install" $?
  HOME="$TMP/home" "$TMP/home/.local/bin/ansible-temple" --check-catalog "$TMP/home/.local/share/ansible-temple/tests/fixture" | grep -q redis; check "real ansible-temple reads its fixture catalogue" $?
fi

# 10. uninstall
out="$(run_script debian --yes --uninstall)"; rc=$?
[ $rc = 0 ] && [ ! -e "$TMP/home/.local/share/ansible-temple" ] && [ ! -L "$TMP/home/.local/bin/ansible-temple" ]; check "--uninstall removes install + symlink" $?

# 11. --catalog / --run / -e (plan only; no clone, no Ollama)
CAT=https://github.com/tlloancy/wp-package-installator-playbooks-two
out="$(run_script debian --dry-run --catalog $CAT --run qwen-3-5-9b)"; rc=$?
[ $rc = 0 ] && echo "$out" | grep -q "ansible-temple $CAT --run qwen-3-5-9b --yes"; check "--dry-run shows the chained ansible-temple --run command" $?
echo "$out" | grep -q "Dry-run: nothing was changed"; check "--catalog/--run --dry-run changes nothing (message)" $?
[ ! -e "$TMP/home/.local/share/ansible-temple" ]; check "--catalog/--run --dry-run writes nothing" $?
echo "$out" | grep -q "administrator rights"; check "plan says the playbook may need sudo" $?
out="$(run_script debian --dry-run --catalog $CAT --run qwen-3-5-9b -e model=qwen3.5:9b -e use_docker=false)"; rc=$?
[ $rc = 0 ] && echo "$out" | grep -q -- "-e model=qwen3.5:9b -e use_docker=false"; check "-e KEY=VALUE is forwarded (repeatable)" $?
out="$(run_script debian --dry-run --catalog=$CAT --run=redis)"; rc=$?
[ $rc = 0 ] && echo "$out" | grep -q -- "--run redis"; check "--catalog=URL and --run=ID forms are accepted" $?
out="$(run_script debian --dry-run --run qwen-3-5-9b)"; rc=$?
[ $rc != 0 ] && echo "$out" | grep -q -- "--run needs --catalog"; check "--run without --catalog is refused" $?
out="$(run_script debian --dry-run --catalog $CAT -e a=b)"; rc=$?
[ $rc != 0 ] && echo "$out" | grep -q -- "-e is only valid with --run"; check "-e without --run is refused" $?
out="$(run_script debian --dry-run --catalog $CAT --run 'x;rm -rf ~')"; rc=$?
[ $rc != 0 ] && echo "$out" | grep -q "Invalid playbook id"; check "playbook id with shell characters is refused" $?
out="$(run_script debian --dry-run --catalog $CAT --run redis -e 'a b=c')"; rc=$?
[ $rc != 0 ] && echo "$out" | grep -q "Invalid -e option"; check "malformed -e key is refused" $?
out="$(run_script debian --dry-run --catalog '--evil' --run redis)"; rc=$?
[ $rc != 0 ] && echo "$out" | grep -q "Invalid catalogue address"; check "catalogue starting with '-' is refused" $?
out="$(run_script debian --dry-run --catalog $CAT)"; rc=$?
[ $rc = 0 ] && echo "$out" | grep -q "open the ansible-temple menu on this catalogue"; check "--catalog alone opens the menu on that catalogue" $?
out="$(run_script debian --dry-run --no-run --catalog $CAT --run redis)"; rc=$?
[ $rc = 0 ] && echo "$out" | grep -q "the playbook is not started"; check "--no-run keeps the playbook from starting" $?
out="$(run_script debian --dry-run --with qwen)"; rc=$?
[ $rc != 0 ]; check "the old --with option is gone" $?
# the Qwen shortcut next to install.sh
out="$(HOME="$TMP/home" LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 PATH="$TMP/stub:$SYSPATH" ANSIBLE_TEMPLE_OS_RELEASE="$TMP/os-debian" bash "$HERE/docs/qwen.sh" --dry-run 2>&1)"; rc=$?
[ $rc = 0 ] && echo "$out" | grep -q "ansible-temple $CAT --run qwen-3-8-27b --yes"; check "docs/qwen.sh --dry-run runs qwen-3-8-27b from playbooks-two" $?
# the install.sh carries the configured base URL, no placeholder left
# 12. default plan uses the vendored copy; --upstream names elestranobaron
out="$(run_script debian --dry-run --skip-deps)"; rc=$?
[ $rc = 0 ] && echo "$out" | grep -q "copy shipped with this repository"; check "default --dry-run plan uses the vendored copy" $?
echo "$out" | grep -q "$HERE/ansible-temple"; check "  ...and names the local ansible-temple/ path" $?
! echo "$out" | grep -q "elestranobaron/ansible-temple.git"; check "  ...and does not clone upstream by default" $?
out="$(run_script debian --dry-run --skip-deps --upstream)"; rc=$?
[ $rc = 0 ] && echo "$out" | grep -q "elestranobaron/ansible-temple.git"; check "--upstream plan clones elestranobaron/ansible-temple" $?
out="$(HOME="$TMP/home" LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 PATH="$TMP/stub:$SYSPATH" ANSIBLE_TEMPLE_OS_RELEASE="$TMP/os-debian" bash -c "cat \"$SCRIPT\" | bash -s -- --dry-run --skip-deps" 2>&1)"; rc=$?
[ $rc = 0 ] && echo "$out" | grep -q "tlloancy/ansible-temple-ui"; check "piped install.sh (no sibling tree) plans a fetch of this UI repo" $?
echo "$out" | grep -q "archive/refs/heads/main.tar.gz"; check "  ...and mentions the tarball fallback" $?

grep -q "@[A-Z_]*@" "$HERE/docs/install.sh" "$HERE/docs/qwen.sh"; [ $? != 0 ]; check "no unreplaced @PLACEHOLDER@ in docs/*.sh" $?

echo; echo "passed: $pass  failed: $fail"
[ "$fail" = 0 ]
