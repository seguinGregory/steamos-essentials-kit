#!/usr/bin/env bash
# Moonlight streaming client helpers: system flatpak detection and purge.
# Moonlight (com.moonlight_stream.Moonlight) installs from flathub, unlike
# Nova which ships a downloadable bundle — so there is no checksum to verify
# here: flathub signs its own refs.
#
# This file is meant to be sourced, not executed. It expects the helpers from
# lib/common.sh (log, warn, die, run, require_cmd, remote_present) to be
# available.
#
# Every critical command is guarded explicitly (|| die / if ! ...): this file
# must not rely on set -e, because a caller may invoke its functions from a
# condition context where set -e is inert.

# shellcheck shell=bash

: "${MOONLIGHT_APP_ID:=com.moonlight_stream.Moonlight}"
: "${MOONLIGHT_REMOTE:=flathub}"

# moonlight_installed: Moonlight counts as installed when its *system*
# flatpak ref answers to `flatpak info` (the kit installs it with --system).
moonlight_installed() {
  command -v flatpak >/dev/null 2>&1 || return 1
  flatpak info --system "$MOONLIGHT_APP_ID" >/dev/null 2>&1
}

# moonlight_purge: remove the Moonlight system flatpak. Any Steam shortcut
# the user created manually is NOT removed: shortcuts.vdf is a binary file
# owned by Steam and the kit deliberately does not edit it.
moonlight_purge() {
  if ! moonlight_installed; then
    log "Moonlight is not installed — nothing to purge"
    return 0
  fi
  log "purging Moonlight (system flatpak $MOONLIGHT_APP_ID)"
  if sudo -n true 2>/dev/null; then
    if ! run sudo -n flatpak uninstall --system -y "$MOONLIGHT_APP_ID"; then
      warn "flatpak uninstall failed — finish manually: sudo flatpak uninstall --system $MOONLIGHT_APP_ID"
    fi
  elif [ -t 0 ]; then
    if ! run sudo flatpak uninstall --system -y "$MOONLIGHT_APP_ID"; then
      warn "flatpak uninstall failed — finish manually: sudo flatpak uninstall --system $MOONLIGHT_APP_ID"
    fi
  else
    warn "removing the system flatpak needs root and no terminal is available for the sudo password;"
    warn "finish manually: sudo flatpak uninstall --system $MOONLIGHT_APP_ID"
  fi
}
