#!/usr/bin/env bash
# Decky Loader helpers: detection, installation via the official
# decky-installer, plugin directory, service restart and purge.
#
# This file is meant to be sourced, not executed. It expects the helpers from
# lib/common.sh (log, warn, die, run, require_cmd) to be available.
#
# Every critical command is guarded explicitly (|| die / if ! ...): this file
# must not rely on set -e, because a caller may invoke its functions from a
# condition context where set -e is inert.

# shellcheck shell=bash

: "${HOMEBREW_DIR:=$HOME/homebrew}"
: "${DECKY_INSTALLER_URL:=https://github.com/SteamDeckHomebrew/decky-installer/releases/latest/download/install.sh}"

# Used by the scripts sourcing this file (install.sh, uninstall.sh,
# scripts/install_plugin.sh, scripts/check.sh).
# shellcheck disable=SC2034
PLUGINS_DIR="$HOMEBREW_DIR/plugins"
LOADER_BINARY="$HOMEBREW_DIR/services/PluginLoader"
LOADER_VERSION_FILE="$HOMEBREW_DIR/services/.loader.version"

# Set to 1 by decky_install only after the installer actually ran and the
# PluginLoader binary is present, 0 otherwise. Read by install.sh to decide
# whether a plugin_loader restart is needed.
# shellcheck disable=SC2034
DECKY_JUST_INSTALLED=0

# decky_installed: the official installer drops the PluginLoader binary in
# ~/homebrew/services; that file is the marker of a working install.
decky_installed() {
  [ -f "$LOADER_BINARY" ]
}

# decky_version: print the installed Decky Loader version, or return 1 when
# it cannot be determined.
decky_version() {
  [ -f "$LOADER_VERSION_FILE" ] || return 1
  tr -d '[:space:]' < "$LOADER_VERSION_FILE"
}

# decky_install: run the official decky-installer. Note that the official
# installer re-execs itself through sudo (it writes a *system* systemd unit
# under /etc/systemd/system), so it needs either passwordless sudo or an
# interactive terminal for the password prompt. When neither is available the
# installation is skipped with a warning: the kit itself does not require
# root, and re-running install.sh later is idempotent.
#
# TOFU note: the installer is downloaded from the mutable "releases/latest"
# URL of the official SteamDeckHomebrew/decky-installer repository, over
# HTTPS, into a mktemp file (mode 0600) before being executed. There is no
# sha256 pin: a compromise of that repository would compromise the install.
# Any download or execution failure is loud and blocking (die).
decky_install() {
  if decky_installed; then
    log "Decky Loader already installed (version $(decky_version 2>/dev/null || printf 'unknown')) — skipping"
    return 0
  fi
  require_cmd curl
  if [ "$DRY_RUN" = "1" ]; then
    printf '[dry-run] would download and run the official Decky installer from %s\n' "$DECKY_INSTALLER_URL" >&2
    return 0
  fi
  local tmp
  tmp=$(mktemp) || die "mktemp failed"
  log "downloading the official Decky installer"
  if ! run curl -fsSL "$DECKY_INSTALLER_URL" -o "$tmp"; then
    rm -f "$tmp"
    die "failed to download the Decky installer from $DECKY_INSTALLER_URL"
  fi
  if [ ! -s "$tmp" ]; then
    rm -f "$tmp"
    die "the downloaded Decky installer is empty (refusing to execute it)"
  fi
  # The official installer re-execs itself as `sudo "$0"` (direct execution of
  # its own path, not `sudo bash "$0"): the downloaded file must carry the
  # executable bit or the re-exec fails with "command not found". mktemp
  # creates it 0600, so set 700 explicitly.
  chmod 700 "$tmp" || { rm -f "$tmp"; die "failed to make the Decky installer executable"; }
  if sudo -n true 2>/dev/null; then
    log "running the Decky installer (passwordless sudo available)"
  elif [ -t 0 ]; then
    warn "sudo requires a password; the Decky installer will prompt for it"
  else
    warn "the official Decky installer needs root (it re-execs via sudo and writes a"
    warn "system systemd unit) but passwordless sudo is unavailable and there is no"
    warn "terminal to prompt for a password. Skipping the Decky Loader installation."
    warn "to install Decky: run ./install.sh directly on the machine, or configure"
    warn "NOPASSWD sudo for this user, then re-run ./install.sh (it is idempotent)."
    rm -f "$tmp"
    return 0
  fi
  if ! run bash "$tmp"; then
    rm -f "$tmp"
    die "the official Decky installer failed (see its output above)"
  fi
  rm -f "$tmp"
  if decky_installed; then
    # Set only now: the installer actually ran and produced a working install.
    # Read by install.sh after this function returns.
    # shellcheck disable=SC2034
    DECKY_JUST_INSTALLED=1
    log "Decky Loader installed (version $(decky_version 2>/dev/null || printf 'unknown'))"
  else
    die "the Decky installer finished but $LOADER_BINARY was not found"
  fi
}

# decky_ensure_plugins_writable: the official Decky installer runs as root
# after its sudo re-exec and can leave $PLUGINS_DIR owned by root, which
# makes every plugin install fail with "Permission denied" (observed on a
# real SteamOS 3 target). Take the directory back when passwordless sudo is
# available; otherwise warn with the manual command and let the plugin
# installs fail loudly. No-op when the directory does not exist yet or is
# already writable.
decky_ensure_plugins_writable() {
  [ -d "$PLUGINS_DIR" ] || return 0
  [ -w "$PLUGINS_DIR" ] && return 0
  local user
  user=$(id -un)
  if sudo -n true 2>/dev/null; then
    log "plugin directory $PLUGINS_DIR is not writable — taking it back via sudo"
    if ! run sudo chown -R "$user" "$PLUGINS_DIR"; then
      warn "failed to chown $PLUGINS_DIR — plugin installs will fail"
      warn "manual fix: sudo chown -R $user $PLUGINS_DIR"
    fi
  else
    warn "plugin directory $PLUGINS_DIR is not writable (owned by root?) and"
    warn "passwordless sudo is unavailable. Plugin installs will fail."
    warn "manual fix: sudo chown -R $user $PLUGINS_DIR"
  fi
}

# decky_restart: restart the plugin_loader systemd service so that Decky picks
# up newly installed plugins. The unit is a *system* service (the official
# installer writes /etc/systemd/system/plugin_loader.service), so try
# passwordless sudo first, then the user bus, then give up with the manual
# command. A restart failure is a warning, not a fatal error.
decky_restart() {
  if ! command -v systemctl >/dev/null 2>&1; then
    warn "systemctl not found — skipping the plugin_loader restart"
    return 0
  fi
  if ! systemctl cat plugin_loader.service >/dev/null 2>&1; then
    warn "plugin_loader.service unit not found — skipping the restart (is Decky Loader installed?)"
    return 0
  fi
  log "restarting plugin_loader.service"
  if sudo -n true 2>/dev/null; then
    if run sudo -n systemctl restart plugin_loader.service; then
      return 0
    fi
    warn "sudo systemctl restart plugin_loader failed"
  fi
  if run systemctl --user restart plugin_loader.service; then
    return 0
  fi
  warn "could not restart plugin_loader (root privileges required)"
  warn "please run: sudo systemctl restart plugin_loader"
}

# decky_purge: remove Decky Loader completely (homebrew directory and the
# plugin_loader service). Root-owned files that cannot be removed without
# root are reported with the manual commands to finish the purge.
decky_purge() {
  if ! decky_installed; then
    log "Decky Loader is not installed — nothing to purge"
    return 0
  fi
  log "purging Decky Loader (homebrew directory + plugin_loader service)"
  local need_root=0
  if command -v systemctl >/dev/null 2>&1 && systemctl cat plugin_loader.service >/dev/null 2>&1; then
    run systemctl stop plugin_loader.service 2>/dev/null || need_root=1
    run systemctl disable plugin_loader.service 2>/dev/null || need_root=1
  fi
  run rm -rf "$HOMEBREW_DIR" || warn "could not remove $HOMEBREW_DIR"
  if [ -e /etc/systemd/system/plugin_loader.service ]; then
    run rm -f /etc/systemd/system/plugin_loader.service 2>/dev/null || need_root=1
  fi
  if [ "$need_root" = "1" ]; then
    warn "some Decky files are root-owned and could not be removed without root;"
    warn "finish the purge manually with:"
    warn "  sudo systemctl disable --now plugin_loader"
    warn "  sudo rm -f /etc/systemd/system/plugin_loader.service"
    warn "  rm -rf \"$HOMEBREW_DIR\""
  fi
}
