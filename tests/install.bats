#!/usr/bin/env bats
# Tests for install.sh: preflight, dry-run, idempotence, --no-decky,
# confirmation, --target deployment, failure handling and mock-piloted
# failure branches.

load test_helper

setup() {
  setup_kit_env
}

@test "install.sh --dry-run writes nothing" {
  run bash "$KIT_ROOT/install.sh" --dry-run -y
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run]"* ]]
  [ ! -e "$STEAMOS_KIT_OPT_DIR" ]
  [ ! -e "$HOME/homebrew" ]
}

@test "install.sh installs the kit files, decky and the enabled plugins" {
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  [ -f "$STEAMOS_KIT_OPT_DIR/install.sh" ]
  [ -f "$STEAMOS_KIT_OPT_DIR/uninstall.sh" ]
  [ -f "$STEAMOS_KIT_OPT_DIR/lib/common.sh" ]
  [ -f "$STEAMOS_KIT_OPT_DIR/lib/decky.sh" ]
  [ -f "$STEAMOS_KIT_OPT_DIR/config/plugins.list" ]
  [ -f "$STEAMOS_KIT_OPT_DIR/scripts/install_plugin.sh" ]
  [ -f "$STEAMOS_KIT_OPT_DIR/scripts/check.sh" ]
  # executables are installed with the exec bit, libraries/config without
  [ -x "$STEAMOS_KIT_OPT_DIR/install.sh" ]
  [ -x "$STEAMOS_KIT_OPT_DIR/uninstall.sh" ]
  [ -x "$STEAMOS_KIT_OPT_DIR/scripts/check.sh" ]
  [ -x "$STEAMOS_KIT_OPT_DIR/scripts/install_plugin.sh" ]
  [ ! -x "$STEAMOS_KIT_OPT_DIR/lib/common.sh" ]
  [ ! -x "$STEAMOS_KIT_OPT_DIR/config/plugins.list" ]
  [ -f "$HOME/homebrew/services/PluginLoader" ]
  [ -f "$HOME/homebrew/plugins/Decky-Framegen/plugin.json" ]
  [ -f "$HOME/homebrew/plugins/hltb-for-deck/plugin.json" ]
  # plugin_loader was restarted exactly once (something changed)
  [ "$(grep -c '^restart plugin_loader.service$' "$MOCK_SYSTEMCTL_STATE/calls.log")" -eq 1 ]
}

@test "install.sh is idempotent: a second run is a no-op" {
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  [[ "$output" == *"unchanged: "* ]]
  [[ "$output" == *"already installed"* ]]
  [[ "$output" == *"idempotent no-op"* ]]
  # still exactly one plugin_loader restart after two runs
  [ "$(grep -c '^restart plugin_loader.service$' "$MOCK_SYSTEMCTL_STATE/calls.log")" -eq 1 ]
}

@test "install.sh --no-decky installs only the kit files" {
  run bash "$KIT_ROOT/install.sh" -y --no-decky
  [ "$status" -eq 0 ]
  [ -f "$STEAMOS_KIT_OPT_DIR/scripts/check.sh" ]
  [ ! -e "$HOME/homebrew" ]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
}

@test "install.sh aborts when the confirmation is declined" {
  run bash -c "printf 'n\n' | bash '$KIT_ROOT/install.sh'"
  [ "$status" -eq 1 ]
  [[ "$output" == *"aborted by user"* ]]
  [ ! -e "$STEAMOS_KIT_OPT_DIR" ]
}

@test "install.sh preflight warns but continues on a non-SteamOS system" {
  printf 'ID=arch\nPRETTY_NAME="Arch Linux"\n' > "$OS_RELEASE_FILE"
  run bash "$KIT_ROOT/install.sh" --dry-run -y
  [ "$status" -eq 0 ]
  [[ "$output" == *"SteamOS not detected"* ]]
}

@test "install.sh skips Decky with a warning when sudo and tty are unavailable" {
  export MOCK_SUDO_FAIL=1
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  [[ "$output" == *"Skipping the Decky Loader installation"* ]]
  [ ! -f "$HOME/homebrew/services/PluginLoader" ]
  # the kit files and the plugins are still installed
  [ -f "$STEAMOS_KIT_OPT_DIR/scripts/check.sh" ]
  [ -f "$HOME/homebrew/plugins/Decky-Framegen/plugin.json" ]
}

@test "install.sh warns (non fatal) when the plugin_loader restart fails" {
  export MOCK_SYSTEMCTL_RESTART_FAIL=1
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  [[ "$output" == *"could not restart plugin_loader"* ]]
  [[ "$output" == *"please run: sudo systemctl restart plugin_loader"* ]]
}

@test "install.sh fails loudly when the Decky installer download fails" {
  export MOCK_CURL_FAIL_URL=decky-installer
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 1 ]
  [[ "$output" == *"failed to download the Decky installer"* ]]
  [ ! -f "$HOME/homebrew/services/PluginLoader" ]
}

@test "install.sh --target deploys with rsync and runs install.sh over ssh" {
  run bash "$KIT_ROOT/install.sh" --target deck@mock-host -y --no-decky
  [ "$status" -eq 0 ]
  grep -qF -- "--exclude=.git" "$MOCK_CALLS_LOG"
  grep -qF "deck@mock-host:/tmp/steamos-essentials-kit.MOCK12/" "$MOCK_CALLS_LOG"
  grep -qF "ssh deck@mock-host cd '/tmp/steamos-essentials-kit.MOCK12' && bash './install.sh' -y --no-decky" "$MOCK_CALLS_LOG"
  # the remote temporary directory is cleaned up afterwards
  grep -qF "ssh deck@mock-host rm -rf '/tmp/steamos-essentials-kit.MOCK12'" "$MOCK_CALLS_LOG"
}

@test "install.sh --target --dry-run neither rsyncs nor sshs" {
  run bash "$KIT_ROOT/install.sh" --target deck@mock-host --dry-run -y
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run] would rsync the kit to deck@mock-host"* ]]
  [ ! -s "$MOCK_CALLS_LOG" ]
}

@test "install.sh --target propagates the remote exit status" {
  export MOCK_SSH_REMOTE_RC=3
  run bash "$KIT_ROOT/install.sh" --target deck@mock-host -y
  [ "$status" -eq 3 ]
  # the remote temporary directory is still cleaned up
  grep -qF "ssh deck@mock-host rm -rf '/tmp/steamos-essentials-kit.MOCK12'" "$MOCK_CALLS_LOG"
}

@test "install.sh --target cleans up the remote directory when rsync fails" {
  export MOCK_RSYNC_FAIL=1
  run bash "$KIT_ROOT/install.sh" --target deck@mock-host -y
  [ "$status" -eq 1 ]
  [[ "$output" == *"rsync to deck@mock-host:/tmp/steamos-essentials-kit.MOCK12 failed"* ]]
  grep -qF "ssh deck@mock-host rm -rf '/tmp/steamos-essentials-kit.MOCK12'" "$MOCK_CALLS_LOG"
}

@test "install.sh --target refuses a polluted mktemp output (motd/banner)" {
  export MOCK_SSH_MKTEMP_OUTPUT="Welcome to this machine
/tmp/steamos-essentials-kit.MOCK12"
  run bash "$KIT_ROOT/install.sh" --target deck@mock-host -y
  [ "$status" -eq 1 ]
  [[ "$output" == *"unexpected mktemp output"* ]]
  # no rsync and no rm -rf on an unvalidated path
  ! grep -q '^rsync ' "$MOCK_CALLS_LOG"
  ! grep -qF "rm -rf" "$MOCK_CALLS_LOG"
}

@test "install.sh takes back a root-owned plugins directory via sudo" {
  # The official Decky installer runs as root after its sudo re-exec and can
  # leave ~/homebrew/plugins owned by root (observed on a real SteamOS
  # target). Simulate it: Decky already installed, plugins dir not writable.
  mkdir -p "$HOME/homebrew/services" "$HOME/homebrew/plugins"
  printf 'fake PluginLoader binary\n' > "$HOME/homebrew/services/PluginLoader"
  printf 'v4.0.0-mock\n' > "$HOME/homebrew/services/.loader.version"
  touch "$MOCK_SYSTEMCTL_STATE/plugin_loader.service.present"
  touch "$MOCK_SYSTEMCTL_STATE/plugin_loader.service.active"
  chmod 0555 "$HOME/homebrew/plugins"
  [ ! -w "$HOME/homebrew/plugins" ]

  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  [[ "$output" == *"taking it back via sudo"* ]]
  grep -q '^chown ' "$MOCK_CALLS_LOG"
  # the mock chown made the directory writable: plugins could be installed
  [ -f "$HOME/homebrew/plugins/Decky-Framegen/plugin.json" ]
  [ -f "$HOME/homebrew/plugins/hltb-for-deck/plugin.json" ]
}

@test "install.sh warns with the manual chown when a root-owned plugins directory has no sudo" {
  mkdir -p "$HOME/homebrew/services" "$HOME/homebrew/plugins"
  printf 'fake PluginLoader binary\n' > "$HOME/homebrew/services/PluginLoader"
  printf 'v4.0.0-mock\n' > "$HOME/homebrew/services/.loader.version"
  touch "$MOCK_SYSTEMCTL_STATE/plugin_loader.service.present"
  touch "$MOCK_SYSTEMCTL_STATE/plugin_loader.service.active"
  chmod 0555 "$HOME/homebrew/plugins"
  export MOCK_SUDO_FAIL=1

  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 1 ]
  [[ "$output" == *"manual fix: sudo chown -R"* ]]
  # no chown attempted without passwordless sudo
  ! grep -q '^chown ' "$MOCK_CALLS_LOG"
}

@test "install.sh without --nova does not install Nova (opt-in)" {
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  [[ "$output" == *"Nova not requested (use --nova"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
  ! grep -q '^flatpak install' "$MOCK_CALLS_LOG"
  [ ! -e "$STEAM_USERDATA_DIR" ]
}

@test "install.sh --nova installs Nova and registers its Steam shortcut" {
  run bash "$KIT_ROOT/install.sh" -y --nova
  [ "$status" -eq 0 ]
  [ -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
  grep -q 'com.papi_ux.Nova' "$STEAM_USERDATA_DIR/mockuser/config/shortcuts.vdf"
  # the Nova scripts are installed with the kit (executable) and the library without
  [ -f "$STEAMOS_KIT_OPT_DIR/lib/nova.sh" ]
  [ ! -x "$STEAMOS_KIT_OPT_DIR/lib/nova.sh" ]
  [ -x "$STEAMOS_KIT_OPT_DIR/scripts/install_nova.sh" ]
  [ -x "$STEAMOS_KIT_OPT_DIR/scripts/register_nova_shortcut.sh" ]
}

@test "install.sh --nova warns but succeeds when Steam is running during shortcut registration" {
  export MOCK_STEAM_RUNNING=1
  run bash "$KIT_ROOT/install.sh" -y --nova
  [ "$status" -eq 0 ]
  # the flatpak is installed, only the shortcut registration was refused
  [ -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
  [[ "$output" == *"the Nova Steam shortcut was not registered"* ]]
  [ ! -e "$STEAM_USERDATA_DIR" ]
}

@test "install.sh --nova with sudo unavailable warns about sudo, not about Steam" {
  export MOCK_SUDO_FAIL=1
  run bash "$KIT_ROOT/install.sh" -y --nova < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"Skipping the Nova installation"* ]]
  [[ "$output" == *"Nova was not installed (see the sudo warning above)"* ]]
  # no misleading "close Steam" track, no registration attempted
  [[ "$output" != *"the Nova Steam shortcut was not registered"* ]]
  ! grep -q '^flatpak run' "$MOCK_CALLS_LOG"
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
}

@test "install.sh --nova is idempotent: a second run skips install and registration" {
  run bash "$KIT_ROOT/install.sh" -y --nova
  [ "$status" -eq 0 ]
  run bash "$KIT_ROOT/install.sh" -y --nova
  [ "$status" -eq 0 ]
  # one single flatpak install and one single registration across both runs
  [ "$(grep -c '^flatpak install' "$MOCK_CALLS_LOG")" -eq 1 ]
  [ "$(grep -c '^flatpak run' "$MOCK_CALLS_LOG")" -eq 1 ]
}

@test "install.sh --nova fails when the Nova sha256 does not match" {
  export MOCK_NOVA_SHA256="0000000000000000000000000000000000000000000000000000000000000000  Nova-Linux-x86_64-alpha.flatpak"
  run bash "$KIT_ROOT/install.sh" -y --nova
  [ "$status" -eq 1 ]
  [[ "$output" == *"sha256 mismatch"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
}

@test "install.sh --dry-run --nova works without flatpak in PATH" {
  # Restricted PATH with only the tools the scripts need before their
  # dry-run check: no flatpak, no curl, no mocks at all. --no-decky keeps
  # the test focused on the Nova dry-run path (the Decky path has its own
  # require_cmd curl, out of scope here).
  local bin="$BATS_TEST_TMPDIR/no-flatpak-bin"
  mkdir -p "$bin"
  ln -s "$(command -v bash)" "$bin/bash"
  ln -s "$(command -v dirname)" "$bin/dirname"
  run env PATH="$bin" bash "$KIT_ROOT/install.sh" --dry-run -y --no-decky --nova
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run] would install Nova"* ]]
  [[ "$output" == *"[dry-run] would run: flatpak run com.papi_ux.Nova --register-steam-shortcut"* ]]
  [ ! -e "$STEAMOS_KIT_OPT_DIR" ]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
}

@test "install.sh without --moonlight does not install Moonlight (opt-in)" {
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  [[ "$output" == *"Moonlight not requested (use --moonlight"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.moonlight_stream.Moonlight" ]
  ! grep -q 'com.moonlight_stream.Moonlight' "$MOCK_CALLS_LOG"
}

@test "install.sh --moonlight installs Moonlight end to end" {
  run bash "$KIT_ROOT/install.sh" -y --moonlight
  [ "$status" -eq 0 ]
  [ -f "$MOCK_FLATPAK_STATE/installed/com.moonlight_stream.Moonlight" ]
  grep -qF 'flatpak install --system -y --noninteractive flathub com.moonlight_stream.Moonlight' "$MOCK_CALLS_LOG"
  # the Moonlight scripts are installed with the kit (executable) and the library without
  [ -f "$STEAMOS_KIT_OPT_DIR/lib/moonlight.sh" ]
  [ ! -x "$STEAMOS_KIT_OPT_DIR/lib/moonlight.sh" ]
  [ -x "$STEAMOS_KIT_OPT_DIR/scripts/install_moonlight.sh" ]
}

@test "install.sh --moonlight with sudo unavailable warns about sudo" {
  export MOCK_SUDO_FAIL=1
  run bash "$KIT_ROOT/install.sh" -y --moonlight < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"Skipping the Moonlight installation"* ]]
  [[ "$output" == *"Moonlight was not installed (see the sudo warning above)"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.moonlight_stream.Moonlight" ]
  ! grep -q '^flatpak install' "$MOCK_CALLS_LOG"
}

@test "install.sh --moonlight is idempotent: a second run skips the install" {
  run bash "$KIT_ROOT/install.sh" -y --moonlight
  [ "$status" -eq 0 ]
  run bash "$KIT_ROOT/install.sh" -y --moonlight
  [ "$status" -eq 0 ]
  [ "$(grep -c 'flatpak install.*com.moonlight_stream.Moonlight' "$MOCK_CALLS_LOG")" -eq 1 ]
}

@test "install.sh --dry-run --moonlight works without flatpak in PATH" {
  local bin="$BATS_TEST_TMPDIR/no-flatpak-bin"
  mkdir -p "$bin"
  ln -s "$(command -v bash)" "$bin/bash"
  ln -s "$(command -v dirname)" "$bin/dirname"
  run env PATH="$bin" bash "$KIT_ROOT/install.sh" --dry-run -y --no-decky --moonlight
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run] would install Moonlight"* ]]
  [ ! -e "$STEAMOS_KIT_OPT_DIR" ]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.moonlight_stream.Moonlight" ]
}
