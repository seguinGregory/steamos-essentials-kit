#!/usr/bin/env bash
# Install the Moonlight streaming client (com.moonlight_stream.Moonlight) as
# a *system* flatpak from flathub. Unlike Nova, Moonlight comes from a flatpak
# remote, not a downloadable bundle: there is no checksum to verify here,
# flathub signs its own refs. Idempotent: skipped when Moonlight is already
# installed, unless --force is given.
#
# Moonlight has no official Steam shortcut registration mechanism (unlike
# Nova's --register-steam-shortcut): this script only installs the flatpak.
# To launch Moonlight from Steam Gaming Mode, add it once in Steam:
# Games > Add a Non-Steam Game (Moonlight appears in the applications list).
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/../lib/common.sh"
# shellcheck source=lib/moonlight.sh
source "$SCRIPT_DIR/../lib/moonlight.sh"

usage() {
  cat <<'EOF'
Usage: install_moonlight.sh [options]

Install the Moonlight streaming client (com.moonlight_stream.Moonlight) as a
system flatpak from flathub (sudo required). The freedesktop runtime is
fetched from flathub automatically when missing (the flathub remote must be
configured). Moonlight has no official Steam shortcut registration: add it
once in Steam via Games > Add a Non-Steam Game.

Options:
  -f, --force    reinstall even if Moonlight is already installed
  -h, --help     show this help

Environment:
  MOONLIGHT_APP_ID   flatpak ref to install (default: com.moonlight_stream.Moonlight)
  MOONLIGHT_REMOTE   flatpak remote to install from (default: flathub)
  DRY_RUN=1          print what would be done without writing anything

Exit status:
  0   installed, already installed (skip), or dry-run
  2   skipped: sudo unavailable (no root, no terminal to prompt)
  1   any failure (flatpak error, missing remote)
EOF
}

main() {
  local force=0
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -f|--force) force=1 ;;
      -h|--help)  usage; return 0 ;;
      *)          die "unknown argument: $1 (see --help)" ;;
    esac
    shift
  done

  # Dry-run first: it must never fail on the environment (no flatpak,
  # Moonlight already installed) and never write anything.
  if [ "$DRY_RUN" = "1" ]; then
    printf '[dry-run] would install Moonlight (%s) as a system flatpak from %s\n' "$MOONLIGHT_APP_ID" "$MOONLIGHT_REMOTE" >&2
    return 0
  fi

  require_cmd flatpak

  local already=0
  if moonlight_installed; then
    already=1
    if [ "$force" != "1" ]; then
      log "Moonlight ($MOONLIGHT_APP_ID) is already installed — skipping (use --force to reinstall)"
      return 0
    fi
  fi

  # System flatpak install: root is required. Same contract as the Nova and
  # Decky installers: passwordless sudo, an interactive prompt when a
  # terminal is available, otherwise skip with exit code 2 so callers show
  # the sudo-oriented warning.
  local -a as_root=(sudo)
  if sudo -n true 2>/dev/null; then
    as_root=(sudo -n)
  elif [ -t 0 ]; then
    warn "sudo requires a password; the flatpak install will prompt for it"
  else
    warn "installing Moonlight as a system flatpak needs root, but passwordless sudo is"
    warn "unavailable and there is no terminal to prompt for a password. Skipping the Moonlight installation."
    warn "to install Moonlight: run ./scripts/install_moonlight.sh directly on the machine, or configure"
    warn "NOPASSWD sudo, then re-run ./install.sh (it is idempotent)."
    return 2
  fi

  if ! remote_present "$MOONLIGHT_REMOTE"; then
    die "flatpak remote '$MOONLIGHT_REMOTE' is not configured — add it first (for flathub: sudo flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo)"
  fi

  local -a install_args=(install --system -y --noninteractive)
  if [ "$already" = "1" ]; then
    install_args+=(--reinstall)
  fi
  install_args+=("$MOONLIGHT_REMOTE" "$MOONLIGHT_APP_ID")
  log "installing Moonlight as a system flatpak from $MOONLIGHT_REMOTE (sudo)"
  if ! run "${as_root[@]}" flatpak "${install_args[@]}"; then
    die "the flatpak install of Moonlight failed (see its output above)"
  fi
  if ! moonlight_installed; then
    die "the flatpak install finished but $MOONLIGHT_APP_ID is not installed"
  fi
  log "Moonlight installed (system flatpak: $MOONLIGHT_APP_ID)"
  info "to launch it from Steam Gaming Mode: Games > Add a Non-Steam Game, then pick Moonlight"
}

main "$@"
