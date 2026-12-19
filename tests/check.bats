#!/usr/bin/env bats
# Tests for scripts/check.sh: exit 0 when the machine is healthy, non-zero
# when Decky, the service or a plugin is missing or incomplete. Also validates
# the copy installed by install.sh, which must work standalone.

load test_helper

setup() {
  setup_kit_env
}

@test "check.sh fails when nothing is installed" {
  run bash "$KIT_ROOT/scripts/check.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Decky Loader is NOT installed"* ]]
  [[ "$output" == *"some checks FAILED"* ]]
}

@test "check.sh exits 0 after a full install (run from the installed copy)" {
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  run bash "$STEAMOS_KIT_OPT_DIR/scripts/check.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Decky Loader is installed"* ]]
  [[ "$output" == *"plugin_loader.service is active"* ]]
  [[ "$output" == *"Decky Loader version: v0.0.0-mock"* ]]
  [[ "$output" == *"plugin installed: Decky-Framegen"* ]]
  [[ "$output" == *"plugin installed: hltb-for-deck"* ]]
  [[ "$output" == *"all checks passed"* ]]
}

@test "check.sh fails when an enabled plugin is missing" {
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  rm -rf "$HOME/homebrew/plugins/hltb-for-deck"
  run bash "$STEAMOS_KIT_OPT_DIR/scripts/check.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"plugin MISSING or incomplete: hltb-for-deck"* ]]
}

@test "check.sh fails when a plugin directory has no plugin.json (partial install)" {
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  rm -f "$HOME/homebrew/plugins/Decky-Framegen/plugin.json"
  run bash "$STEAMOS_KIT_OPT_DIR/scripts/check.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"plugin MISSING or incomplete: Decky-Framegen"* ]]
}

@test "check.sh fails when plugin_loader is not active" {
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  rm -f "$MOCK_SYSTEMCTL_STATE/plugin_loader.service.active"
  run bash "$STEAMOS_KIT_OPT_DIR/scripts/check.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"plugin_loader.service is not active"* ]]
}

@test "install.sh and check.sh skip plugins marked off" {
  # A kit copy with an extra "off" entry: install.sh reads its own
  # config/plugins.list, check.sh honors STEAMOS_KIT_PLUGINS_LIST. If the
  # install skip broke, the mock curl would 404 on the unknown repo and the
  # install would fail.
  local kit_copy="$BATS_TEST_TMPDIR/kit-off"
  mkdir -p "$kit_copy"
  cp -r "$KIT_ROOT/." "$kit_copy/"
  rm -rf "$kit_copy/.git"
  printf 'example/off-plugin|off|must be skipped by install and check\n' >> "$kit_copy/config/plugins.list"
  run bash "$kit_copy/install.sh" -y
  [ "$status" -eq 0 ]
  [ ! -d "$HOME/homebrew/plugins/off-plugin" ]
  run env STEAMOS_KIT_PLUGINS_LIST="$kit_copy/config/plugins.list" \
    bash "$STEAMOS_KIT_OPT_DIR/scripts/check.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"skip: off-plugin (marked 'off'"* ]]
  [[ "$output" == *"all checks passed"* ]]
}

@test "check.sh without --nova skips the Nova checks (opt-in)" {
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  run bash "$STEAMOS_KIT_OPT_DIR/scripts/check.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"skip: Nova (use --nova to check it)"* ]]
  [[ "$output" == *"all checks passed"* ]]
}

@test "check.sh --nova fails when the Nova shortcut is missing" {
  run bash "$KIT_ROOT/install.sh" -y --nova
  [ "$status" -eq 0 ]
  rm -rf "$STEAM_USERDATA_DIR"
  run bash "$STEAMOS_KIT_OPT_DIR/scripts/check.sh" --nova
  [ "$status" -eq 1 ]
  [[ "$output" == *"Nova is installed"* ]]
  [[ "$output" == *"Nova Steam shortcut is NOT registered"* ]]
}

@test "check.sh --nova fails when Nova is not installed" {
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  run bash "$STEAMOS_KIT_OPT_DIR/scripts/check.sh" --nova
  [ "$status" -eq 1 ]
  [[ "$output" == *"Nova is NOT installed"* ]]
  [[ "$output" == *"Nova Steam shortcut is NOT registered"* ]]
}

@test "check.sh --nova exits 0 after a full install with Nova" {
  run bash "$KIT_ROOT/install.sh" -y --nova
  [ "$status" -eq 0 ]
  run bash "$STEAMOS_KIT_OPT_DIR/scripts/check.sh" --nova
  [ "$status" -eq 0 ]
  [[ "$output" == *"Nova is installed (com.papi_ux.Nova)"* ]]
  [[ "$output" == *"Nova Steam shortcut is registered"* ]]
  [[ "$output" == *"all checks passed"* ]]
}

@test "check.sh --nova does not mistake another game (Nova Drift) for the Nova shortcut" {
  run bash "$KIT_ROOT/install.sh" -y --nova
  [ "$status" -eq 0 ]
  # Overwrite the registered shortcut with one that only mentions "Nova Drift".
  printf 'AppName\nNova Drift\nExe\nflatpak run org.example.NovaDrift\n' \
    > "$STEAM_USERDATA_DIR/mockuser/config/shortcuts.vdf"
  run bash "$STEAMOS_KIT_OPT_DIR/scripts/check.sh" --nova
  [ "$status" -eq 1 ]
  [[ "$output" == *"Nova is installed"* ]]
  [[ "$output" == *"Nova Steam shortcut is NOT registered"* ]]
}

@test "check.sh without --moonlight skips the Moonlight checks (opt-in)" {
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  run bash "$STEAMOS_KIT_OPT_DIR/scripts/check.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"skip: Moonlight (use --moonlight to check it)"* ]]
  [[ "$output" == *"all checks passed"* ]]
}

@test "check.sh --moonlight fails when Moonlight is not installed" {
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  run bash "$STEAMOS_KIT_OPT_DIR/scripts/check.sh" --moonlight
  [ "$status" -eq 1 ]
  [[ "$output" == *"Moonlight is NOT installed"* ]]
}

@test "check.sh --moonlight exits 0 after a full install with Moonlight" {
  run bash "$KIT_ROOT/install.sh" -y --moonlight
  [ "$status" -eq 0 ]
  run bash "$STEAMOS_KIT_OPT_DIR/scripts/check.sh" --moonlight
  [ "$status" -eq 0 ]
  [[ "$output" == *"Moonlight is installed (com.moonlight_stream.Moonlight)"* ]]
  [[ "$output" == *"all checks passed"* ]]
}
