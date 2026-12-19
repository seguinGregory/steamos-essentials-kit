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
