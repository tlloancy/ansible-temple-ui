#!/usr/bin/env bash
# install.sh - installs ansible-temple (Linux only), then, if asked, runs one
# playbook of a catalogue with it.
# By default this script installs the vendored copy shipped in this repository
# (ansible-temple/ : elestranobaron/ansible-temple at 19f6ce4 plus a minimal
# CLI patch for --run, -e, --dry-run, --yes). License: GPL-3.0-or-later (see
# that folder's COPYING). Use --upstream (or ANSIBLE_TEMPLE_SOURCE=upstream)
# to clone https://github.com/elestranobaron/ansible-temple instead.
# This script and its page: https://tlloancy.github.io/ansible-temple-ui/
#
# What it does, in this order, and prints before doing anything:
#   1. installs python3, git and ansible with your distribution's package
#      manager, only the ones that are missing (sudo, never hidden);
#   2. installs ansible-temple into ~/.local/share/ansible-temple
#      (vendored copy of this repo, unless --upstream);
#   3. links ~/.local/bin/ansible-temple to it;
#   4. with --run ID: runs that playbook (ansible-temple CATALOG --run ID --yes)
#      after the plan and your confirmation; without it: opens the menu
#      unless --no-run is given.
#
# Usage:
#   curl -fsSL https://tlloancy.github.io/ansible-temple-ui/install.sh | bash
#   curl -fsSL https://tlloancy.github.io/ansible-temple-ui/install.sh | bash -s -- --catalog URL --run ID
#   curl -fsSL https://tlloancy.github.io/ansible-temple-ui/install.sh | bash -s -- --dry-run --catalog URL --run ID
# If the Pages URL is unreachable:
#   curl -fsSL https://raw.githubusercontent.com/tlloancy/ansible-temple-ui/main/docs/install.sh | bash
#
# Options: see --help.

set -euo pipefail

# Everything lives in main(), called on the last line: a download cut in the
# middle never runs half a script.
main() {
  local UI_REPO="${ANSIBLE_TEMPLE_UI_REPO:-https://github.com/tlloancy/ansible-temple-ui}"
  case "$UI_REPO" in @*|"") UI_REPO="https://github.com/tlloancy/ansible-temple-ui" ;; esac
  local UPSTREAM_REPO="${ANSIBLE_TEMPLE_UPSTREAM_REPO:-https://github.com/elestranobaron/ansible-temple.git}"
  local SOURCE="${ANSIBLE_TEMPLE_SOURCE:-vendored}"
  case "$SOURCE" in @*|"") SOURCE=vendored ;; esac
  local REF="${ANSIBLE_TEMPLE_REF:-main}"
  # If set, this is treated as a complete ansible-temple git repository
  # (legacy override, same as --source upstream with that URL).
  local REPO_URL="${ANSIBLE_TEMPLE_REPO_URL:-}"
  local SHARE="${XDG_DATA_HOME:-$HOME/.local/share}/ansible-temple"
  local BINDIR="$HOME/.local/bin"
  local OS_RELEASE="${ANSIBLE_TEMPLE_OS_RELEASE:-/etc/os-release}"
  local YES=0 DRY=0 NORUN=0 SKIPDEPS=0 UNINSTALL=0
  local CATALOG="" RUNID="" EXTRA=()
  local LANG_FR=0
  case "${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}" in fr*) LANG_FR=1 ;; esac

  local B="" R="" G="" Y="" N=""
  if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    B=$'\033[1m'; R=$'\033[31m'; G=$'\033[32m'; Y=$'\033[33m'; N=$'\033[0m'
  fi

  # t "texte français" "english text"
  t() { if [ "$LANG_FR" = 1 ]; then printf '%s' "$1"; else printf '%s' "$2"; fi; }
  say()  { printf '%s\n' "$(t "$1" "$2")"; }
  info() { printf '%s==>%s %s\n' "$B" "$N" "$(t "$1" "$2")"; }
  warn() { printf '%s!%s %s\n' "$Y" "$N" "$(t "$1" "$2")" >&2; }
  die()  { printf '%sx%s %s\n' "$R" "$N" "$(t "$1" "$2")" >&2; exit 1; }

  usage() {
    cat <<USAGE
install.sh - ansible-temple (Linux only / Linux uniquement)

  --dry-run, --check   $(t "affiche le plan et les commandes, ne modifie rien" "print the plan and the commands, change nothing")
  -y, --yes            $(t "ne demande pas de confirmation (sudo demandera quand même votre mot de passe)" "skip the confirmation (sudo still asks for your password)")
  --no-run             $(t "installe sans lancer ansible-temple à la fin" "install, do not start ansible-temple at the end")
  --skip-deps          $(t "n'installe pas python3/git/ansible (vous les avez déjà)" "do not install python3/git/ansible (you already have them)")
  --ref REF            $(t "branche ou tag du dépôt à installer (défaut : main)" "branch or tag of the repository to install (default: main)")
  --upstream           $(t "installer ansible-temple depuis le dépôt en amont (elestranobaron) au lieu de la copie de ce dépôt" "install ansible-temple from the upstream repository (elestranobaron) instead of this repository's copy")
  --source vendored|upstream  $(t "même choix que ci-dessus (défaut : vendored)" "same choice as above (default: vendored)")
  --uninstall          $(t "retire ansible-temple (pas ansible, pas vos services déployés)" "remove ansible-temple (not ansible, not your deployed services)")
  --catalog URL        $(t "catalogue de playbooks à utiliser (dépôt git avec manifest.json)" "playbook catalogue to use (git repository with manifest.json)")
  --run ID             $(t "après l'installation, lance le playbook ID de ce catalogue sans le menu (plan et confirmation d'abord)" "after installing, run playbook ID of that catalogue without the menu (plan and confirmation first)")
  -e KEY=VALUE         $(t "option du playbook (répétable, avec --run)" "playbook option (repeatable, with --run)")
  -h, --help           $(t "cette aide" "this help")

$(t "Par défaut, ansible-temple est pris dans le dossier ansible-temple/ de ce dépôt." "By default, ansible-temple comes from this repository's ansible-temple/ folder.")
$(t "Sources :" "Sources:") $UI_REPO  $UPSTREAM_REPO  https://tlloancy.github.io/ansible-temple-ui/
USAGE
  }

  while [ $# -gt 0 ]; do
    case "$1" in
      --dry-run|--check) DRY=1 ;;
      -y|--yes) YES=1 ;;
      --no-run) NORUN=1 ;;
      --skip-deps) SKIPDEPS=1 ;;
      --uninstall) UNINSTALL=1 ;;
      --upstream) SOURCE=upstream ;;
      --source)
        [ $# -ge 2 ] || die "--source demande vendored ou upstream." "--source needs vendored or upstream."
        SOURCE="$2"; shift ;;
      --source=*) SOURCE="${1#--source=}" ;;
      --catalog)
        [ $# -ge 2 ] || die "--catalog demande une adresse." "--catalog needs an address."
        CATALOG="$2"; shift ;;
      --catalog=*) CATALOG="${1#--catalog=}" ;;
      --run)
        [ $# -ge 2 ] || die "--run demande l'identifiant d'un playbook." "--run needs a playbook id."
        RUNID="$2"; shift ;;
      --run=*) RUNID="${1#--run=}" ;;
      -e|--extra)
        [ $# -ge 2 ] || die "-e demande KEY=VALUE." "-e needs KEY=VALUE."
        EXTRA+=("$2"); shift ;;
      --extra=*) EXTRA+=("${1#--extra=}") ;;
      --ref)
        [ $# -ge 2 ] || die "--ref demande une valeur." "--ref needs a value."
        REF="$2"; shift ;;
      --ref=*) REF="${1#--ref=}" ;;
      -h|--help) usage; return 0 ;;
      *) usage >&2; die "Option inconnue : $1" "Unknown option: $1" ;;
    esac
    shift
  done

  case "$SOURCE" in
    vendored|upstream) ;;
    *) die "Source inconnue : $SOURCE (vendored ou upstream)." "Unknown source: $SOURCE (vendored or upstream)." ;;
  esac
  if [ -n "$REPO_URL" ]; then
    SOURCE=upstream
  else
    REPO_URL="$UPSTREAM_REPO"
  fi

  if [ -n "$RUNID" ]; then
    case "$RUNID" in
      *[!A-Za-z0-9._-]*|-*|"") die "Identifiant de playbook invalide : $RUNID" "Invalid playbook id: $RUNID" ;;
    esac
  fi
  if [ -n "$CATALOG" ]; then
    case "$CATALOG" in
      -*|*[[:space:]]*) die "Adresse de catalogue invalide : $CATALOG" "Invalid catalogue address: $CATALOG" ;;
    esac
  fi
  if [ -n "$RUNID" ] && [ -z "$CATALOG" ]; then
    die "--run demande --catalog (l'adresse du catalogue qui contient ce playbook)." "--run needs --catalog (the address of the catalogue that holds this playbook)."
  fi
  if [ ${#EXTRA[@]} -gt 0 ] && [ -z "$RUNID" ]; then
    die "-e n'a de sens qu'avec --run." "-e is only valid with --run."
  fi
  local kv
  for kv in ${EXTRA[@]+"${EXTRA[@]}"}; do
    case "$kv" in
      [A-Za-z_]*=*) ;;
      *) die "Option -e invalide : $kv (attendu : KEY=VALUE)" "Invalid -e option: $kv (expected KEY=VALUE)" ;;
    esac
    case "${kv%%=*}" in
      *[!A-Za-z0-9_]*) die "Option -e invalide : $kv (attendu : KEY=VALUE)" "Invalid -e option: $kv (expected KEY=VALUE)" ;;
    esac
  done

  # ---- 1. Linux only ------------------------------------------------------
  local kernel
  kernel="$(uname -s 2>/dev/null || echo unknown)"
  case "$kernel" in
    Linux) ;;
    Darwin) die "ansible-temple est pour Linux uniquement. macOS n'est pas pris en charge." \
                "ansible-temple is Linux only. macOS is not supported." ;;
    MINGW*|MSYS*|CYGWIN*) die "ansible-temple est pour Linux uniquement. Windows n'est pas pris en charge ; utilisez une vraie distribution Linux." \
                "ansible-temple is Linux only. Windows is not supported; use a real Linux distribution." ;;
    *) die "ansible-temple est pour Linux uniquement (système détecté : $kernel)." \
           "ansible-temple is Linux only (detected system: $kernel)." ;;
  esac
  if [ -r /proc/version ] && grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; then
    warn "WSL détecté : l'outil tourne comme sur Linux, mais les playbooks qui utilisent Docker ou systemd peuvent échouer. Non testé." \
         "WSL detected: the tool runs as on Linux, but playbooks that use Docker or systemd may fail. Not tested."
  fi
  if [ -e /run/ostree-booted ] && [ "$SKIPDEPS" = 0 ] && [ "$UNINSTALL" = 0 ]; then
    die "Système immuable (ostree : Silverblue, Kinoite, Bazzite...) : je ne sais pas y installer de paquets. Installez python3, git et ansible vous-même (rpm-ostree ou toolbox), puis relancez avec --skip-deps." \
        "Immutable system (ostree: Silverblue, Kinoite, Bazzite...): I cannot install packages there. Install python3, git and ansible yourself (rpm-ostree or toolbox), then rerun with --skip-deps."
  fi

  # ---- 2. Which distribution ---------------------------------------------
  local id="" like="" pretty="" family="" pm=""
  if [ -r "$OS_RELEASE" ]; then
    id="$(osr ID "$OS_RELEASE")"
    like="$(osr ID_LIKE "$OS_RELEASE")"
    pretty="$(osr PRETTY_NAME "$OS_RELEASE")"
  fi
  local tag
  for tag in $id $like; do
    case "$tag" in
      debian|ubuntu|linuxmint|pop|raspbian|neon|zorin|elementary) family=debian; pm=apt; break ;;
      fedora)                                                      family=fedora; pm=dnf; break ;;
      arch|manjaro|endeavouros|garuda|cachyos|artix)               family=arch;   pm=pacman; break ;;
      opensuse*|suse|sles)                                         family=suse;   pm=zypper; break ;;
    esac
  done
  if [ -z "$family" ] && [ "$SKIPDEPS" = 0 ] && [ "$UNINSTALL" = 0 ]; then
    die "Distribution non prise en charge (${pretty:-inconnue}). Pris en charge : Debian/Ubuntu/Mint, Fedora, Arch, openSUSE. Installez python3, git et ansible vous-même puis relancez avec --skip-deps." \
        "Unsupported distribution (${pretty:-unknown}). Supported: Debian/Ubuntu/Mint, Fedora, Arch, openSUSE. Install python3, git and ansible yourself, then rerun with --skip-deps."
  fi

  # ---- 3. Who am I, how do I get root ------------------------------------
  local SUDO=()
  if [ "$(id -u)" = 0 ]; then
    warn "Lancé en root : ansible-temple sera installé dans le dossier de root." \
         "Running as root: ansible-temple will be installed in root's home."
  elif [ "$SKIPDEPS" = 0 ] && [ "$UNINSTALL" = 0 ]; then
    if command -v sudo >/dev/null 2>&1; then SUDO=(sudo)
    else
      die "sudo est absent : installez-le, ou relancez ce script en root, ou utilisez --skip-deps." \
          "sudo is missing: install it, rerun this script as root, or use --skip-deps."
    fi
  fi

  # ---- uninstall ---------------------------------------------------------
  if [ "$UNINSTALL" = 1 ]; then
    info "Désinstallation d'ansible-temple" "Uninstalling ansible-temple"
    say "Sera supprimé :" "Will be removed:"
    printf '  %s\n  %s\n' "$SHARE" "$BINDIR/ansible-temple (symlink)"
    say "Ne sera PAS touché (à supprimer vous-même si vous voulez) :" "Will NOT be touched (remove yourself if you want to):"
    printf '  %s\n  %s\n  %s\n' "$HOME/.config/ansible-temple" "$HOME/.cache/ansible-temple" "$HOME/.local/state/ansible-temple  $(t "(liste de vos services déployés)" "(list of your deployed services)")"
    say "Ni ansible, ni git, ni les services que vous avez déployés avec l'outil." "Neither ansible, nor git, nor the services you deployed with the tool."
    if [ "$DRY" = 1 ]; then say "Dry-run : rien n'a été modifié." "Dry-run: nothing was changed."; return 0; fi
    confirm "$(t "Continuer ?" "Continue?")" "$YES" || { say "Annulé." "Cancelled."; return 1; }
    if [ -L "$BINDIR/ansible-temple" ] && [ "$(readlink "$BINDIR/ansible-temple")" = "$SHARE/ansible-temple" ]; then
      run rm -f "$BINDIR/ansible-temple"
    fi
    [ -d "$SHARE" ] && run rm -rf -- "$SHARE"
    say "Fait." "Done."
    return 0
  fi

  # Where the vendored tree will come from, if we are not cloning upstream.
  local FETCH_METHOD="" VENDOR="" TAR_URL=""
  find_local_vendor() {
    local here cand
    if [ -n "${ANSIBLE_TEMPLE_VENDOR:-}" ]; then
      if [ -x "${ANSIBLE_TEMPLE_VENDOR}/ansible-temple" ]; then
        (cd "${ANSIBLE_TEMPLE_VENDOR}" && pwd)
        return 0
      fi
      die "ANSIBLE_TEMPLE_VENDOR n'est pas une copie d'ansible-temple : $ANSIBLE_TEMPLE_VENDOR" \
          "ANSIBLE_TEMPLE_VENDOR is not an ansible-temple tree: $ANSIBLE_TEMPLE_VENDOR"
    fi
    if [ -d "$UI_REPO/ansible-temple" ] && [ -x "$UI_REPO/ansible-temple/ansible-temple" ]; then
      (cd "$UI_REPO/ansible-temple" && pwd)
      return 0
    fi
    if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
      here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
      for cand in "$here/../ansible-temple" "$here/ansible-temple"; do
        if [ -x "$cand/ansible-temple" ]; then
          (cd "$cand" && pwd)
          return 0
        fi
      done
    fi
    return 1
  }
  github_tarball_url() {
    local repo="${1%.git}"
    printf '%s/archive/refs/heads/%s.tar.gz' "$repo" "$2"
  }
  if [ "$SOURCE" = upstream ]; then
    FETCH_METHOD=upstream-clone
  elif VENDOR="$(find_local_vendor)"; then
    FETCH_METHOD=local
  else
    FETCH_METHOD=ui-remote
    TAR_URL="$(github_tarball_url "$UI_REPO" "$REF")"
  fi

  install_from_dir() {
    local src="$1" dest
    [ -x "$src/ansible-temple" ] || die "Pas d'exécutable ansible-temple dans $src." "No ansible-temple executable in $src."
    mkdir -p "$(dirname "$SHARE")"
    dest="$(mktemp -d "${SHARE}.new.XXXXXX")"
    tar -C "$src" --exclude .git --exclude '__pycache__' -cf - . | tar -C "$dest" -xf -
    chmod +x "$dest/ansible-temple"
    rm -rf -- "$SHARE"
    mv "$dest" "$SHARE"
  }

  install_from_ui_remote() {
    local work src extract
    work="$(mktemp -d)"
    src=""
    if command -v git >/dev/null 2>&1 && git clone --depth 1 --branch "$REF" "$UI_REPO" "$work/ui"; then
      if [ -x "$work/ui/ansible-temple/ansible-temple" ]; then
        src="$work/ui/ansible-temple"
      fi
    fi
    if [ -z "$src" ]; then
      mkdir -p "$work/tar"
      if command -v curl >/dev/null 2>&1 && curl -fsSL "$TAR_URL" | tar -xz -C "$work/tar"; then
        extract="$(find "$work/tar" -maxdepth 2 -type d -name ansible-temple | head -n 1)"
        if [ -n "$extract" ] && [ -x "$extract/ansible-temple" ]; then
          src="$extract"
        fi
      fi
    fi
    if [ -z "$src" ]; then
      rm -rf "$work"
      die "Impossible de récupérer la copie d'ansible-temple de $UI_REPO (git clone et archive $TAR_URL ont échoué)." \
          "Could not fetch the ansible-temple copy from $UI_REPO (git clone and archive $TAR_URL both failed)."
    fi
    install_from_dir "$src"
    rm -rf "$work"
  }

  install_from_upstream() {
    mkdir -p "$(dirname "$SHARE")"
    if [ -d "$SHARE/.git" ]; then
      local current
      current="$(git -C "$SHARE" remote get-url origin 2>/dev/null || true)"
      if [ "$current" != "$REPO_URL" ]; then
        run rm -rf -- "$SHARE"
        run git clone --depth 1 --branch "$REF" "$REPO_URL" "$SHARE"
      else
        run git -C "$SHARE" fetch --depth 1 origin "$REF"
        run git -C "$SHARE" checkout --quiet --detach FETCH_HEAD
      fi
    else
      [ -e "$SHARE" ] && run rm -rf -- "$SHARE"
      run git clone --depth 1 --branch "$REF" "$REPO_URL" "$SHARE"
    fi
    chmod +x "$SHARE/ansible-temple"
  }

  # ---- 4. What is missing ------------------------------------------------
  local pkgs=()
  if [ "$SKIPDEPS" = 0 ]; then
    command -v python3 >/dev/null 2>&1 || pkgs+=("$(pkgname python3 "$family")")
    command -v git >/dev/null 2>&1 || pkgs+=(git)
    command -v ansible-playbook >/dev/null 2>&1 || pkgs+=(ansible)
  fi
  local install_cmd=()
  if [ ${#pkgs[@]} -gt 0 ]; then
    case "$pm" in
      apt)    install_cmd=(${SUDO[@]+"${SUDO[@]}"} apt-get install -y "${pkgs[@]}") ;;
      dnf)    install_cmd=(${SUDO[@]+"${SUDO[@]}"} dnf install -y "${pkgs[@]}") ;;
      pacman) install_cmd=(${SUDO[@]+"${SUDO[@]}"} pacman -S --needed --noconfirm "${pkgs[@]}") ;;
      zypper) install_cmd=(${SUDO[@]+"${SUDO[@]}"} zypper --non-interactive install "${pkgs[@]}") ;;
    esac
  fi

  # ---- 5. Plan -----------------------------------------------------------
  info "Plan" "Plan"
  say "Système :  ${pretty:-Linux} ($(uname -m))" "System:   ${pretty:-Linux} ($(uname -m))"
  if [ ${#install_cmd[@]} -gt 0 ]; then
    [ "$pm" = apt ] && printf '  1. %s\n' "$(t "mettre à jour la liste des paquets, puis installer (droits administrateur) :" "refresh the package list, then install (administrator rights):")" \
                    || printf '  1. %s\n' "$(t "installer les paquets manquants (droits administrateur) :" "install the missing packages (administrator rights):")"
    [ "$pm" = apt ] && printf '       $ %s\n' "${SUDO[*]:+${SUDO[*]} }apt-get update"
    printf '       $ %s\n' "${install_cmd[*]}"
  else
    printf '  1. %s\n' "$(t "paquets : rien à installer ou ignoré (--skip-deps)" "packages: nothing to install, or skipped (--skip-deps)")"
  fi
  case "$FETCH_METHOD" in
    local)
      printf '  2. %s\n       $ %s  ->  %s\n' \
        "$(t "installer ansible-temple depuis la copie livrée avec ce dépôt :" "install ansible-temple from the copy shipped with this repository:")" \
        "$VENDOR" "$SHARE"
      ;;
    ui-remote)
      printf '  2. %s\n       $ git clone --depth 1 --branch %s %s\n       $ cp -a …/ansible-temple %s\n       %s\n' \
        "$(t "récupérer ce dépôt et installer la copie d'ansible-temple qu'il contient :" "fetch this repository and install the ansible-temple copy it contains:")" \
        "$REF" "$UI_REPO" "$SHARE" \
        "$(t "(repli : archive $TAR_URL)" "(fallback: archive $TAR_URL)")"
      ;;
    upstream-clone)
      printf '  2. %s\n       $ git clone --depth 1 --branch %s %s %s\n' \
        "$(t "récupérer ansible-temple en amont (ou le mettre à jour s'il est déjà là) :" "fetch ansible-temple from upstream (or update it if already there):")" \
        "$REF" "$REPO_URL" "$SHARE"
      ;;
  esac
  printf '  3. %s\n       $ ln -sfn %s %s\n' \
    "$(t "le rendre disponible dans votre PATH :" "make it available in your PATH:")" "$SHARE/ansible-temple" "$BINDIR/ansible-temple"
  local RUN_ARGS=()
  if [ -n "$RUNID" ]; then
    RUN_ARGS=("$CATALOG" --run "$RUNID" --yes)
    for kv in ${EXTRA[@]+"${EXTRA[@]}"}; do RUN_ARGS+=(-e "$kv"); done
  fi
  if [ -n "$RUNID" ]; then
    if [ "$NORUN" = 1 ]; then
      printf '  4. %s\n' "$(t "(--no-run) ansible-temple est installé, le playbook n'est pas lancé" "(--no-run) ansible-temple is installed; the playbook is not started")"
    else
      printf '  4. %s\n       $ ansible-temple %s\n' \
        "$(t "lancer le playbook « $RUNID » du catalogue (le playbook peut demander les droits administrateur, sudo vous demandera votre mot de passe) :" "run playbook '$RUNID' of the catalogue (the playbook may need administrator rights; sudo will ask for your password):")" \
        "$(printf '%q ' "${RUN_ARGS[@]}")"
    fi
  elif [ "$NORUN" = 1 ]; then
    printf '  4. %s\n' "$(t "(--no-run) ne pas lancer ansible-temple" "(--no-run) do not start ansible-temple")"
  elif [ -n "$CATALOG" ]; then
    printf '  4. %s\n       $ ansible-temple %s\n' "$(t "ouvrir le menu d'ansible-temple sur ce catalogue : vous choisissez un service, rien ne se déploie sans votre accord" "open the ansible-temple menu on this catalogue: you pick a service, nothing is deployed without your say-so")" "$CATALOG"
  else
    printf '  4. %s\n       $ ansible-temple\n' "$(t "ouvrir le menu ansible-temple : vous choisissez un service, rien ne se déploie sans votre accord" "open the ansible-temple menu: you pick a service, nothing is deployed without your say-so")"
  fi
  if [ -n "$RUNID" ] && [ "$NORUN" = 0 ]; then
    say "Après votre confirmation, ce script installe l'outil puis lance ce playbook. Rien n'est exécuté avant." \
        "After your confirmation, this script installs the tool and then runs that playbook. Nothing runs before."
  else
    say "Ce script ne déploie aucun service par lui-même." "This script deploys no service by itself."
  fi

  if [ "$DRY" = 1 ]; then
    say "Dry-run : rien n'a été modifié." "Dry-run: nothing was changed."
    return 0
  fi
  confirm "$(t "Continuer ?" "Continue?")" "$YES" || { say "Annulé. Rien n'a été modifié." "Cancelled. Nothing was changed."; return 1; }

  # ---- 6. Do it ----------------------------------------------------------
  if [ ${#install_cmd[@]} -gt 0 ]; then
    info "Paquets (sudo vous demandera votre mot de passe)" "Packages (sudo will ask for your password)"
    [ "$pm" = apt ] && run ${SUDO[@]+"${SUDO[@]}"} apt-get update
    run "${install_cmd[@]}"
  fi
  if [ "$FETCH_METHOD" = upstream-clone ] || [ "$FETCH_METHOD" = ui-remote ]; then
    command -v git >/dev/null 2>&1 || command -v curl >/dev/null 2>&1 || die "git (ou curl) est introuvable." "git (or curl) not found."
  fi
  if [ "$FETCH_METHOD" = upstream-clone ]; then
    command -v git >/dev/null 2>&1 || die "git est introuvable." "git not found."
  fi
  command -v python3 >/dev/null 2>&1 || die "python3 est introuvable." "python3 not found."
  command -v ansible-playbook >/dev/null 2>&1 || die "ansible-playbook est introuvable : installez le paquet ansible, ou relancez sans --skip-deps." \
                                                     "ansible-playbook not found: install the ansible package, or rerun without --skip-deps."
  python3 -c 'import curses' 2>/dev/null || die "Le module curses de python3 manque (installez python3 complet)." "python3 curses module is missing (install the full python3 package)."

  info "ansible-temple" "ansible-temple"
  mkdir -p "$(dirname "$SHARE")" "$BINDIR"
  case "$FETCH_METHOD" in
    local)      run install_from_dir "$VENDOR" ;;
    ui-remote)  run install_from_ui_remote ;;
    upstream-clone) install_from_upstream ;;
  esac
  chmod +x "$SHARE/ansible-temple"
  run ln -sfn "$SHARE/ansible-temple" "$BINDIR/ansible-temple"

  local version
  version="$("$SHARE/ansible-temple" --version 2>/dev/null || echo ansible-temple)"
  printf '%s✓%s %s\n' "$G" "$N" "$version"

  case ":$PATH:" in
    *":$BINDIR:"*) ;;
    *) warn "$BINDIR n'est pas dans votre PATH. Ajoutez : export PATH=\"\$HOME/.local/bin:\$PATH\" (puis rouvrez le terminal). En attendant : $BINDIR/ansible-temple" \
            "$BINDIR is not in your PATH. Add: export PATH=\"\$HOME/.local/bin:\$PATH\" (then reopen the terminal). Meanwhile: $BINDIR/ansible-temple" ;;
  esac

  if [ "$NORUN" = 1 ]; then
    if [ -n "$RUNID" ]; then
      say "Installé. Pour lancer le playbook : ansible-temple $CATALOG --run $RUNID" \
          "Installed. To run the playbook: ansible-temple $CATALOG --run $RUNID"
    else
      say "Installé. Lancez : ansible-temple" "Installed. Start it with: ansible-temple"
    fi
    return 0
  fi
  if [ -n "$RUNID" ]; then
    # an ansible-temple without --run would fail with a confusing usage error
    if ! "$SHARE/ansible-temple" --help 2>&1 | grep -q -- '--run'; then
      die "Cette version d'ansible-temple ne connaît pas --run (elle est installée, mais pas le playbook). Lancez : ansible-temple $CATALOG" \
          "This ansible-temple version has no --run (it is installed, the playbook was not run). Run: ansible-temple $CATALOG"
    fi
    info "Playbook « $RUNID »" "Playbook '$RUNID'"
    run "$SHARE/ansible-temple" ${RUN_ARGS[@]+"${RUN_ARGS[@]}"}
    return $?
  fi
  if ( : </dev/tty ) 2>/dev/null; then
    info "Ouverture d'ansible-temple (q pour quitter)" "Opening ansible-temple (q to quit)"
    if [ -n "$CATALOG" ]; then
      "$SHARE/ansible-temple" "$CATALOG" </dev/tty
    else
      "$SHARE/ansible-temple" </dev/tty
    fi
  else
    say "Pas de terminal interactif ici. Installé : lancez ansible-temple dans un terminal." \
        "No interactive terminal here. Installed: run ansible-temple in a terminal."
  fi
}

# pkgname python3 <family>: package that provides python3 with curses
pkgname() {
  case "$2" in
    arch) echo python ;;
    *)    echo python3 ;;
  esac
}

# osr KEY FILE: value of KEY in an os-release file, read as text (never executed)
osr() {
  sed -n "s/^$1=//p" "$2" | head -n 1 | sed -e 's/^"//' -e 's/"$//' -e "s/^'//" -e "s/'\$//"
}

# run CMD...: print the command (so sudo is never hidden), then run it
run() {
  printf '  $ %s\n' "$*"
  "$@"
}

# confirm QUESTION YES: ask on the terminal (stdin is the script when piped)
confirm() {
  local question="$1" yes="$2" answer=""
  [ "$yes" = 1 ] && return 0
  if ! ( : </dev/tty ) 2>/dev/null; then
    printf 'x %s\n' "$(t "Pas de terminal pour demander. Relancez avec --yes." "No terminal to ask on. Rerun with --yes.")" >&2
    return 1
  fi
  read -r -p "$question [y/o/N] " answer </dev/tty || return 1
  case "$answer" in y|Y|yes|YES|o|O|oui|OUI) return 0 ;; *) return 1 ;; esac
}

main "$@"
