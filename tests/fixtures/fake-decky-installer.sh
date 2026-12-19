#!/usr/bin/env bash
# Fake Decky installer used by the test suite. It mimics the layout created
# by the official decky-installer: ~/homebrew/services/PluginLoader binary and
# ~/homebrew/services/.loader.version version file. It also marks the
# plugin_loader unit as present/active in the mock systemctl state.
set -euo pipefail

# Mimic the official installer's re-exec: [ "$UID" -eq 0 ] || exec sudo "$0".
# The real installer runs as root after sudo, so it does not loop; the mock
# sudo is a pass-through that keeps the same UID, so a guard env var stands
# in for "now root". This makes the suite fail if the kit downloads the
# installer without the executable bit (mktemp creates it 0600): the mock
# sudo exec "$@" cannot run a non-executable file, exactly like real sudo.
if [ "${FAKE_DECKEY_REEXEC_DONE:-0}" != "1" ]; then
  export FAKE_DECKEY_REEXEC_DONE=1
  exec sudo "$0" -s -- "$@"
fi

mkdir -p "$HOME/homebrew/services" "$HOME/homebrew/plugins"
printf 'fake PluginLoader binary\n' > "$HOME/homebrew/services/PluginLoader"
chmod +x "$HOME/homebrew/services/PluginLoader"
printf 'v0.0.0-mock\n' > "$HOME/homebrew/services/.loader.version"

if [ -n "${MOCK_SYSTEMCTL_STATE:-}" ]; then
  touch "$MOCK_SYSTEMCTL_STATE/plugin_loader.service.present"
  touch "$MOCK_SYSTEMCTL_STATE/plugin_loader.service.active"
fi

printf 'fake decky installer: done\n'
