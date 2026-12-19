#!/usr/bin/env bash
# Register the Nova Steam shortcut (launchable with the controller from Steam
# Gaming Mode) via Nova's OWN registration mechanism:
#     flatpak run com.papi_ux.Nova --register-steam-shortcut
# Nova edits shortcuts.vdf itself (its flatpak manifest grants it the Steam
# userdata permission); the kit deliberately does NOT reimplement a binary
# shortcuts.vdf editor.
#
# Steam must be CLOSED while registering (Steam rewrites shortcuts.vdf on exit
# and would overwrite the change): the script refuses to run while Steam is
# detected. It backs up shortcuts.vdf before the operation and skips when the
# Nova shortcut is already present (idempotent).
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/../lib/common.sh"
# shellcheck source=lib/nova.sh
source "$SCRIPT_DIR/../lib/nova.sh"

usage() {
  cat <<'EOF'
Usage: register_nova_shortcut.sh [options]

Register the Nova shortcut in Steam via Nova's official mechanism
(flatpak run com.papi_ux.Nova --register-steam-shortcut), so that Nova
appears in Steam Gaming Mode and is launchable with the controller.

Steam must be closed (the script refuses to run while Steam is detected).
A graphical session is required: run this from a Desktop Mode terminal, or
from SSH — the script then assumes DISPLAY=:0 with the per-user runtime
directory when they are unset (see README "Limitations" for the honest limits).

Options:
  -f, --force    re-register even if the Nova shortcut is already present
  -h, --help     show this help

Environment:
  DRY_RUN=1           print what would be done without writing anything
  STEAM_USERDATA_DIR  Steam userdata directory (default: ~/.local/share/Steam/userdata)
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

  # Dry-run first: it must never fail on the environment (Nova not installed,
  # Steam running, no display) and never write anything.
  if [ "$DRY_RUN" = "1" ]; then
    printf '[dry-run] would run: flatpak run %s --register-steam-shortcut (with Steam closed)\n' "$NOVA_APP_ID" >&2
    return 0
  fi

  require_cmd flatpak
  require_cmd pgrep

  if ! nova_installed; then
    die "Nova ($NOVA_APP_ID) is not installed — run scripts/install_nova.sh first"
  fi

  if steam_running; then
    die "Steam is running — close it completely first (Steam > Exit, or: steam -shutdown); shortcuts.vdf must never be edited while Steam runs"
  fi

  if [ "$force" != "1" ] && nova_shortcut_present; then
    log "the Nova shortcut is already present in shortcuts.vdf — skipping (use --force to re-register)"
    return 0
  fi

  if ! resolve_session_env; then
    die "no graphical session detected (DISPLAY and XDG_RUNTIME_DIR are unset and no per-user runtime directory exists); run this script from a terminal inside the graphical session (Desktop Mode on SteamOS), or set DISPLAY and XDG_RUNTIME_DIR manually"
  fi

  # Back up every shortcuts.vdf before Nova touches them (the file is binary
  # and edited indirectly, by Nova itself). Fixed backup name, overwritten on
  # each run: no timestamp collision between two runs in the same second and
  # no unbounded accumulation — only the latest backup is kept.
  local f found=0 bak
  while IFS= read -r f; do
    found=1
    bak="$f.bak-steamos-kit"
    log "backing up $f to $bak"
    cp -p "$f" "$bak" || warn "could not back up $f — continuing anyway"
  done < <(nova_shortcut_files)
  if [ "$found" = "0" ]; then
    warn "no shortcuts.vdf found under $STEAM_USERDATA_DIR (has Steam ever run?) — Nova will create it"
  fi

  log "registering the Nova Steam shortcut (official Nova mechanism, Steam closed)"
  if ! run flatpak run "$NOVA_APP_ID" --register-steam-shortcut; then
    die "Nova could not register the shortcut — a graphical session is required; run this script from a Desktop Mode terminal"
  fi

  if nova_shortcut_present; then
    ok "Nova shortcut registered — launch it from Steam Gaming Mode with the controller"
  else
    warn "the Nova shortcut was not detected in shortcuts.vdf after registration;"
    warn "check Steam (Gaming Mode) — if it is missing, re-run this script with --force"
  fi
}

main "$@"
