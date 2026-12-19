#!/usr/bin/env bash
# Nova streaming client helpers: system flatpak detection, Steam shortcut
# detection in shortcuts.vdf, Steam running check, graphical session
# resolution for SSH sessions and purge.
#
# This file is meant to be sourced, not executed. It expects the helpers from
# lib/common.sh (log, warn, die, run, require_cmd) to be available.
#
# Every critical command is guarded explicitly (|| die / if ! ...): this file
# must not rely on set -e, because a caller may invoke its functions from a
# condition context where set -e is inert.

# shellcheck shell=bash

: "${NOVA_APP_ID:=com.papi_ux.Nova}"
# shellcheck disable=SC2034 # used by the scripts sourcing this file
: "${NOVA_REPO:=papi-ux/nova}"
# shellcheck disable=SC2034 # used by the scripts sourcing this file
: "${NOVA_ASSET:=Nova-Linux-x86_64-alpha.flatpak}"
# shellcheck disable=SC2034 # used by the scripts sourcing this file
: "${NOVA_RUNTIME:=org.kde.Platform//6.10}"
: "${STEAM_USERDATA_DIR:=$HOME/.local/share/Steam/userdata}"

# nova_installed: Nova counts as installed when its *system* flatpak ref
# answers to `flatpak info` (the kit installs it with --system).
nova_installed() {
  command -v flatpak >/dev/null 2>&1 || return 1
  flatpak info --system "$NOVA_APP_ID" >/dev/null 2>&1
}

# nova_runtime_installed: the Nova bundle runs on org.kde.Platform//6.10.
nova_runtime_installed() {
  command -v flatpak >/dev/null 2>&1 || return 1
  flatpak info --system "$NOVA_RUNTIME" >/dev/null 2>&1
}

# flathub_remote_present: when the KDE runtime is missing, flatpak fetches it
# from flathub automatically — but only when the remote is configured. The
# output is captured first (explicit guard + here-string): a failing
# `flatpak remotes` must read as "no flathub", not as a pipefail surprise.
flathub_remote_present() {
  command -v flatpak >/dev/null 2>&1 || return 1
  local remotes
  remotes=$(flatpak remotes --system --columns=name 2>/dev/null) || return 1
  grep -qx 'flathub' <<< "$remotes"
}

# steam_running: shortcuts.vdf must never be edited while Steam runs (Steam
# rewrites the file on exit and would lose the change). Detect the Steam
# bootstrap process, its web helper, its process reaper, and the steam.sh
# bootstrap script (which can show up under a shell process name).
# NOT covered: a gamescope session without any Steam process (gamescope also
# runs standalone games), and the exact process names on SteamOS — to be
# validated on the real target.
steam_running() {
  command -v pgrep >/dev/null 2>&1 || return 1
  pgrep -x steam >/dev/null 2>&1 && return 0
  pgrep -x steamwebhelper >/dev/null 2>&1 && return 0
  pgrep -x reaper >/dev/null 2>&1 && return 0
  pgrep -f 'steam\.sh' >/dev/null 2>&1 && return 0
  return 1
}

# nova_shortcut_files: print the path of every shortcuts.vdf under
# $STEAM_USERDATA_DIR (one per Steam user). None may exist yet.
nova_shortcut_files() {
  local f
  for f in "$STEAM_USERDATA_DIR"/*/config/shortcuts.vdf; do
    [ -f "$f" ] || continue
    printf '%s\n' "$f"
  done
}

# nova_shortcut_present: detection of the Nova shortcut inside the binary
# shortcuts.vdf via the flatpak app id, which appears in the shortcut's
# launch options ("flatpak run com.papi_ux.Nova --standalone"). Only the
# app id is matched: matching the AppName "Nova" alone would false-positive
# on any other game whose name contains "Nova" (Supernova, Nova Drift...).
# grep -a treats the binary file as text.
nova_shortcut_present() {
  local f
  while IFS= read -r f; do
    if grep -aq -e 'com.papi_ux.Nova' "$f" 2>/dev/null; then
      return 0
    fi
  done < <(nova_shortcut_files)
  return 1
}

# resolve_session_env: `flatpak run` needs a graphical session. Over SSH both
# DISPLAY and XDG_RUNTIME_DIR are usually unset; when the per-user runtime
# directory exists, assume the local session (DISPLAY=:0) and export both.
# Returns 1 when no session can be assumed: the caller must then ask the user
# to run from a graphical terminal instead of pretending it would work.
resolve_session_env() {
  local runtime_dir=${STEAMOS_KIT_XDG_RUNTIME_DIR:-/run/user/$(id -u)}
  if [ -z "${XDG_RUNTIME_DIR:-}" ] && [ -d "$runtime_dir" ]; then
    XDG_RUNTIME_DIR=$runtime_dir
    export XDG_RUNTIME_DIR
  fi
  if [ -z "${DISPLAY:-}" ]; then
    if [ -n "${XDG_RUNTIME_DIR:-}" ] && [ -d "$XDG_RUNTIME_DIR" ]; then
      DISPLAY=:0
      export DISPLAY
      warn "DISPLAY is not set (SSH session?) — assuming the local graphical session: DISPLAY=$DISPLAY XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR"
    else
      return 1
    fi
  fi
  return 0
}

# nova_purge: remove the Nova system flatpak. The Steam shortcut is NOT
# removed: shortcuts.vdf is a binary file owned by Steam and the kit
# deliberately does not edit it (Nova registers the shortcut itself); the
# user removes the shortcut in Steam if desired.
nova_purge() {
  if ! nova_installed; then
    log "Nova is not installed — nothing to purge"
    return 0
  fi
  log "purging Nova (system flatpak $NOVA_APP_ID)"
  if sudo -n true 2>/dev/null; then
    if ! run sudo -n flatpak uninstall --system -y "$NOVA_APP_ID"; then
      warn "flatpak uninstall failed — finish manually: sudo flatpak uninstall --system $NOVA_APP_ID"
    fi
  elif [ -t 0 ]; then
    if ! run sudo flatpak uninstall --system -y "$NOVA_APP_ID"; then
      warn "flatpak uninstall failed — finish manually: sudo flatpak uninstall --system $NOVA_APP_ID"
    fi
  else
    warn "removing the system flatpak needs root and no terminal is available for the sudo password;"
    warn "finish manually: sudo flatpak uninstall --system $NOVA_APP_ID"
  fi
  if nova_shortcut_present; then
    warn "the Nova Steam shortcut is still registered in shortcuts.vdf — the kit does not edit"
    warn "that binary file; remove the shortcut in Steam (right-click > Manage > Remove non-Steam game)"
  fi
}
