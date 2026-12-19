#!/usr/bin/env bash
# steamos-essentials-kit uninstaller: remove the kit files and the kit
# plugins (the ones marked "on" in config/plugins.list). With --purge-decky,
# also remove Decky Loader itself; with --purge-nova / --purge-moonlight,
# also remove the Nova / Moonlight streaming clients (system flatpaks).
# Idempotent: re-running it is a no-op.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
# shellcheck source=lib/decky.sh
source "$SCRIPT_DIR/lib/decky.sh"
# shellcheck source=lib/nova.sh
source "$SCRIPT_DIR/lib/nova.sh"
# shellcheck source=lib/moonlight.sh
source "$SCRIPT_DIR/lib/moonlight.sh"

usage() {
  cat <<'EOF'
Usage: uninstall.sh [options]

Remove the steamos-essentials-kit from this machine (kit files + kit
plugins), or from a remote Steam Machine over SSH with --target.

Options:
  -y, --yes               do not ask for confirmation
      --dry-run           print what would be done without writing anything
      --purge-decky       also remove Decky Loader itself (~/homebrew and the
                          plugin_loader service)
      --purge-nova        also remove the Nova streaming client (system flatpak;
                          the Steam shortcut is kept, see README "Limitations")
      --purge-moonlight   also remove the Moonlight streaming client (system flatpak)
      --target USER@HOST  rsync the kit to the target and run uninstall.sh there
  -h, --help              show this help
EOF
}

main() {
  local assume_yes=0 purge=0 purge_nova=0 purge_moonlight=0 target=""
  local -a forward=()
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -y|--yes)
        assume_yes=1
        forward+=("$1")
        ;;
      --dry-run)
        DRY_RUN=1
        forward+=("$1")
        ;;
      --purge-decky)
        purge=1
        forward+=("$1")
        ;;
      --purge-nova)
        purge_nova=1
        forward+=("$1")
        ;;
      --purge-moonlight)
        purge_moonlight=1
        forward+=("$1")
        ;;
      --target)
        shift
        [ "$#" -gt 0 ] || die "--target requires a USER@HOST argument"
        target=$1
        ;;
      -h|--help)
        usage
        return 0
        ;;
      *)
        die "unknown argument: $1 (see --help)"
        ;;
    esac
    shift
  done

  ASSUME_YES=$assume_yes
  export DRY_RUN ASSUME_YES

  if [ -n "$target" ]; then
    run_on_target "$target" uninstall.sh "${forward[@]}"
    return
  fi

  confirm "Uninstall the steamos-essentials-kit from this machine?" || die "aborted by user"

  # Collect the kit plugin names *before* removing the kit directory, since
  # this script may itself run from the installed copy.
  local -a plugin_names=()
  local plugins_list="$SCRIPT_DIR/config/plugins.list"
  if [ -r "$plugins_list" ]; then
    local _repo state name
    while IFS='|' read -r _repo state name; do
      if [ "$state" = "on" ]; then
        plugin_names+=("$name")
      fi
    done < <(read_plugins "$plugins_list")
  fi

  local opt=""
  if [ -n "${STEAMOS_KIT_OPT_DIR:-}" ] && [ -d "$STEAMOS_KIT_OPT_DIR" ]; then
    opt=$STEAMOS_KIT_OPT_DIR
  elif [ -d /opt/steamos-essentials-kit ]; then
    opt=/opt/steamos-essentials-kit
  elif [ -d "$HOME/.local/share/steamos-essentials-kit" ]; then
    opt="$HOME/.local/share/steamos-essentials-kit"
  fi

  case "$opt" in
    "")
      log "no kit installation found — nothing to remove"
      ;;
    /|/etc|/usr|"$HOME")
      die "refusing to remove $opt"
      ;;
    */steamos-essentials-kit)
      log "removing the kit files from $opt"
      run rm -rf "$opt" || warn "could not remove $opt"
      ;;
    *)
      die "refusing to remove $opt (expected a */steamos-essentials-kit directory)"
      ;;
  esac

  local removed=0 dest
  local name
  for name in "${plugin_names[@]}"; do
    dest="$PLUGINS_DIR/$name"
    if [ -d "$dest" ]; then
      log "removing the kit plugin $name"
      run rm -rf "$dest" || warn "could not remove $dest"
      removed=1
    fi
  done

  if [ "$removed" = "1" ] && decky_installed; then
    decky_restart
  fi

  if [ "$purge" = "1" ]; then
    decky_purge
  else
    log "Decky Loader kept installed (use --purge-decky to remove it too)"
  fi

  if [ "$purge_nova" = "1" ]; then
    nova_purge
  elif nova_installed; then
    log "Nova kept installed (use --purge-nova to remove it too)"
  fi

  if [ "$purge_moonlight" = "1" ]; then
    moonlight_purge
  elif moonlight_installed; then
    log "Moonlight kept installed (use --purge-moonlight to remove it too)"
  fi

  log "uninstall done"
}

main "$@"
