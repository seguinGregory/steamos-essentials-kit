#!/usr/bin/env bash
# Diagnostic for the steamos-essentials-kit: verify that Decky Loader is
# installed and active, that the kit plugins are present, and report the
# Decky version. With --nova / --moonlight, also verify that the Nova /
# Moonlight streaming clients are installed (Nova: with its Steam shortcut).
# The exit status is non-zero when any check fails.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/../lib/common.sh"
# shellcheck source=lib/decky.sh
source "$SCRIPT_DIR/../lib/decky.sh"
# shellcheck source=lib/nova.sh
source "$SCRIPT_DIR/../lib/nova.sh"
# shellcheck source=lib/moonlight.sh
source "$SCRIPT_DIR/../lib/moonlight.sh"

PLUGINS_LIST=${STEAMOS_KIT_PLUGINS_LIST:-"$SCRIPT_DIR/../config/plugins.list"}

usage() {
  cat <<'EOF'
Usage: check.sh [options]

Verify the steamos-essentials-kit installation (Decky Loader, kit plugins).
Exit status is non-zero when any check fails. The Nova streaming client
(system flatpak + Steam shortcut) is only checked when --nova is passed, and
the Moonlight streaming client (system flatpak) only when --moonlight is
passed.

Options:
      --nova      also check the Nova streaming client (flatpak + shortcut)
      --moonlight also check the Moonlight streaming client (flatpak)
  -h, --help      show this help
EOF
}

main() {
  local with_nova=0 with_moonlight=0
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --nova)      with_nova=1 ;;
      --moonlight) with_moonlight=1 ;;
      -h|--help)   usage; return 0 ;;
      *)           die "unknown argument: $1 (see --help)" ;;
    esac
    shift
  done

  local rc=0

  log "steamos-essentials-kit diagnostic"

  # 1. Decky Loader installed.
  if decky_installed; then
    ok "Decky Loader is installed ($LOADER_BINARY)"
  else
    ko "Decky Loader is NOT installed (expected $LOADER_BINARY)"
    rc=1
  fi

  # 2. plugin_loader service active (it is a *system* service: the official
  #    installer writes /etc/systemd/system/plugin_loader.service).
  if ! command -v systemctl >/dev/null 2>&1; then
    ko "systemctl not found — cannot verify that plugin_loader is active"
    rc=1
  elif ! systemctl cat plugin_loader.service >/dev/null 2>&1; then
    ko "plugin_loader.service unit not found — Decky Loader is not set up"
    rc=1
  elif systemctl is-active --quiet plugin_loader.service 2>/dev/null; then
    ok "plugin_loader.service is active"
  else
    ko "plugin_loader.service is not active (start it with: sudo systemctl enable --now plugin_loader)"
    rc=1
  fi

  # 3. Decky version (informational: an unknown version is not a failure).
  local version
  if version=$(decky_version); then
    ok "Decky Loader version: $version"
  else
    info "Decky Loader version: unknown ($LOADER_VERSION_FILE not found)"
  fi

  # 4. Kit plugins (only the ones marked "on" in plugins.list are required).
  if [ ! -r "$PLUGINS_LIST" ]; then
    ko "plugins list not found: $PLUGINS_LIST"
    rc=1
  else
    local _repo state name dest
    while IFS='|' read -r _repo state name; do
      dest="$PLUGINS_DIR/$name"
      if [ "$state" != "on" ]; then
        info "skip: $name (marked '$state' in plugins.list)"
        continue
      fi
      # A plugin counts as installed only when its plugin.json is in place:
      # a partial directory (interrupted install) is reported as KO.
      if [ -f "$dest/plugin.json" ]; then
        ok "plugin installed: $name ($dest)"
      else
        ko "plugin MISSING or incomplete: $name (expected $dest/plugin.json)"
        rc=1
      fi
    done < <(read_plugins "$PLUGINS_LIST")
  fi

  # 5. Nova streaming client (system flatpak + Steam shortcut), only when
  #    --nova was passed (Nova is opt-in).
  if [ "$with_nova" != "1" ]; then
    info "skip: Nova (use --nova to check it)"
  else
    if nova_installed; then
      ok "Nova is installed ($NOVA_APP_ID)"
    else
      ko "Nova is NOT installed (expected the system flatpak $NOVA_APP_ID — run scripts/install_nova.sh)"
      rc=1
    fi
    if nova_shortcut_present; then
      ok "Nova Steam shortcut is registered"
    else
      ko "Nova Steam shortcut is NOT registered (run scripts/register_nova_shortcut.sh with Steam closed)"
      rc=1
    fi
  fi

  # 6. Moonlight streaming client (system flatpak), only when --moonlight
  #    was passed (Moonlight is opt-in). No shortcut check: Moonlight has no
  #    official registration mechanism, the user adds it in Steam manually.
  if [ "$with_moonlight" != "1" ]; then
    info "skip: Moonlight (use --moonlight to check it)"
  else
    if moonlight_installed; then
      ok "Moonlight is installed ($MOONLIGHT_APP_ID)"
    else
      ko "Moonlight is NOT installed (expected the system flatpak $MOONLIGHT_APP_ID — run scripts/install_moonlight.sh)"
      rc=1
    fi
  fi

  if [ "$rc" -eq 0 ]; then
    log "all checks passed"
  else
    log "some checks FAILED"
  fi
  return "$rc"
}

main "$@"
