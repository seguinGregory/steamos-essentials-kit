#!/usr/bin/env bash
# steamos-essentials-kit installer: Decky Loader + kit plugins, plus the Nova
# and Moonlight streaming clients on demand (--nova, --moonlight). Idempotent:
# re-running it is a no-op when nothing changed. Can deploy and run itself on
# a remote machine with --target user@host.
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
Usage: install.sh [options]

Install the steamos-essentials-kit (Decky Loader + plugins) on this machine,
or deploy the kit to a remote Steam Machine over SSH and run the installer
there. The Nova and Moonlight streaming clients are opt-in: pass --nova or
--moonlight to also install them (system flatpaks; Nova also registers its
Steam shortcut).

Options:
  -y, --yes               do not ask for confirmation
      --dry-run           print what would be done without writing anything
      --no-decky          skip Decky Loader and plugin installation (kit files only)
      --nova              also install the Nova streaming client (flatpak + Steam shortcut)
      --moonlight         also install the Moonlight streaming client (flatpak from flathub)
      --target USER@HOST  rsync the kit to the target and run install.sh there
  -h, --help              show this help

The kit only writes inside /opt/steamos-essentials-kit (or
~/.local/share/steamos-essentials-kit when /opt is not writable) and ~,
plus transient files in /tmp (cleaned up). Exceptions: the official Decky
installer writes a systemd unit in /etc via sudo, and Nova installs a
*system* flatpak via sudo and registers a Steam shortcut in
~/.local/share/Steam (via Nova's own registration mechanism).
EOF
}

main() {
  local assume_yes=0 no_decky=0 with_nova=0 with_moonlight=0 target=""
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
      --no-decky)
        no_decky=1
        forward+=("$1")
        ;;
      --nova)
        with_nova=1
        forward+=("$1")
        ;;
      --moonlight)
        with_moonlight=1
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
    run_on_target "$target" install.sh "${forward[@]}"
    return
  fi

  preflight
  confirm "Install the steamos-essentials-kit on this machine?" || die "aborted by user"

  local opt
  opt=$(opt_dir)
  log "installing the kit files into $opt"

  # Executables get mode 0755 so they can be run directly once installed;
  # libraries and config stay 0644.
  local f mode
  for f in install.sh uninstall.sh lib/common.sh lib/decky.sh lib/nova.sh lib/moonlight.sh config/plugins.list scripts/install_plugin.sh scripts/install_nova.sh scripts/register_nova_shortcut.sh scripts/install_moonlight.sh scripts/check.sh; do
    mode=0644
    case "$f" in
      install.sh|uninstall.sh|scripts/*.sh) mode=0755 ;;
    esac
    install_file "$SCRIPT_DIR/$f" "$opt/$f" "$mode"
  done

  if [ "$no_decky" = "1" ]; then
    log "--no-decky given: skipping Decky Loader and plugins"
  else
    # Simple command on purpose: set -e stays active inside the function, so
    # a failing critical command aborts the install instead of being silently
    # ignored (a function called from a || context would disable set -e).
    install_decky_and_plugins
  fi

  if [ "$with_nova" = "1" ]; then
    install_nova_and_shortcut
  else
    log "Nova not requested (use --nova to install the Nova streaming client)"
  fi

  if [ "$with_moonlight" = "1" ]; then
    install_moonlight_client
  else
    log "Moonlight not requested (use --moonlight to install the Moonlight streaming client)"
  fi

  log "done. Verify the installation with: $opt/scripts/check.sh"
}

# install_nova_and_shortcut: install the Nova streaming client (system
# flatpak, sha256-verified, scripts/install_nova.sh), then register its Steam
# shortcut via Nova's own mechanism (scripts/register_nova_shortcut.sh).
# Returns 1 when the flatpak install failed (like a plugin failure: the
# install aborts). A skip for missing sudo (install_nova.sh exit code 2)
# shows the sudo-oriented warning, NOT the Steam-closed one; a shortcut
# registration failure (Steam running, no graphical session) is a warning
# only — re-run scripts/register_nova_shortcut.sh later with Steam closed.
install_nova_and_shortcut() {
  local rc=0
  bash "$SCRIPT_DIR/scripts/install_nova.sh" || rc=$?
  case "$rc" in
    0)
      if ! bash "$SCRIPT_DIR/scripts/register_nova_shortcut.sh"; then
        warn "the Nova Steam shortcut was not registered — close Steam completely, then run:"
        warn "  scripts/register_nova_shortcut.sh"
      fi
      ;;
    2)
      # Skipped for missing sudo: install_nova.sh already explained the cause.
      warn "Nova was not installed (see the sudo warning above) — configure sudo,"
      warn "then re-run ./install.sh --nova (idempotent)"
      ;;
    *)
      warn "the Nova installation failed — fix the cause and re-run ./install.sh (idempotent)"
      return 1
      ;;
  esac
  return 0
}

# install_decky_and_plugins: install Decky Loader (unless already present),
# then every plugin marked "on" in config/plugins.list, and restart
# plugin_loader only when something actually changed (idempotent no-op
# otherwise). Returns 1 when an enabled plugin failed to install; critical
# failures (Decky installer download/execution) abort via die.
install_decky_and_plugins() {
  local changed=0 failed=0
  local plugins_list="$SCRIPT_DIR/config/plugins.list"
  [ -r "$plugins_list" ] || die "plugins list not found: $plugins_list"

  decky_install
  if [ "$DECKY_JUST_INSTALLED" = "1" ]; then
    changed=1
  fi
  decky_ensure_plugins_writable

  local repo state name dest
  while IFS='|' read -r repo state name; do
    if [ "$state" != "on" ]; then
      continue
    fi
    dest="$PLUGINS_DIR/$name"
    # A plugin counts as installed only when its plugin.json is in place: a
    # partial directory (interrupted install) is reinstalled cleanly.
    if [ -f "$dest/plugin.json" ]; then
      log "plugin $name already installed — skipping"
      continue
    fi
    log "installing plugin $repo"
    if bash "$SCRIPT_DIR/scripts/install_plugin.sh" "$repo"; then
      changed=1
    else
      warn "plugin $repo failed to install"
      failed=1
    fi
  done < <(read_plugins "$plugins_list")

  if [ "$changed" = "1" ]; then
    decky_restart
  else
    log "nothing changed — skipping the plugin_loader restart (idempotent no-op)"
  fi

  if [ "$failed" = "1" ]; then
    warn "some plugins failed to install; re-run ./install.sh after fixing the cause,"
    warn "or inspect the machine with scripts/check.sh"
    return 1
  fi
  return 0
}


# install_moonlight_client: install the Moonlight streaming client (system
# flatpak from flathub, scripts/install_moonlight.sh). Moonlight has no
# official Steam shortcut registration, so there is no register step: the
# user adds the shortcut once in Steam (Games > Add a Non-Steam Game).
# Same contract as install_nova_and_shortcut: exit code 2 (missing sudo)
# shows the sudo-oriented warning; any other failure aborts the install.
install_moonlight_client() {
  local rc=0
  bash "$SCRIPT_DIR/scripts/install_moonlight.sh" || rc=$?
  case "$rc" in
    0)
      ;;
    2)
      # Skipped for missing sudo: install_moonlight.sh already explained.
      warn "Moonlight was not installed (see the sudo warning above) — configure sudo,"
      warn "then re-run ./install.sh --moonlight (idempotent)"
      ;;
    *)
      warn "the Moonlight installation failed — fix the cause and re-run ./install.sh (idempotent)"
      return 1
      ;;
  esac
}

main "$@"
