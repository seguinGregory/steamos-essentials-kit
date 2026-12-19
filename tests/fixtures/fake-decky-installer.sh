#!/usr/bin/env bash
# Fake Decky installer used by the test suite. It mimics the layout created
# by the official decky-installer: ~/homebrew/services/PluginLoader binary and
# ~/homebrew/services/.loader.version version file. It also marks the
# plugin_loader unit as present/active in the mock systemctl state.
set -euo pipefail

mkdir -p "$HOME/homebrew/services" "$HOME/homebrew/plugins"
printf 'fake PluginLoader binary\n' > "$HOME/homebrew/services/PluginLoader"
chmod +x "$HOME/homebrew/services/PluginLoader"
printf 'v0.0.0-mock\n' > "$HOME/homebrew/services/.loader.version"

if [ -n "${MOCK_SYSTEMCTL_STATE:-}" ]; then
  touch "$MOCK_SYSTEMCTL_STATE/plugin_loader.service.present"
  touch "$MOCK_SYSTEMCTL_STATE/plugin_loader.service.active"
fi

printf 'fake decky installer: done\n'
