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

@test "check.sh does not require plugins marked off" {
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  run bash "$STEAMOS_KIT_OPT_DIR/scripts/check.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"skip: decky-steamgriddb (marked 'off'"* ]]
  [[ "$output" == *"skip: TabMaster (marked 'off'"* ]]
}
