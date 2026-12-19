#!/usr/bin/env bats
# Tests for scripts/install_plugin.sh: release zip download, asset selection,
# nested and flat plugin roots, atomic staging, idempotence, --force,
# partial-install recovery, error cases, token handling and dry-run.

load test_helper

setup() {
  setup_kit_env
}

@test "install_plugin.sh installs the latest release zip (nested root)" {
  run bash "$KIT_ROOT/scripts/install_plugin.sh" xXJSONDeruloXx/Decky-Framegen
  [ "$status" -eq 0 ]
  [ -f "$HOME/homebrew/plugins/Decky-Framegen/plugin.json" ]
  [ -f "$HOME/homebrew/plugins/Decky-Framegen/main.py" ]
  grep -q '"name": "Decky-Framegen"' "$HOME/homebrew/plugins/Decky-Framegen/plugin.json"
  # no staging leftovers
  [ -z "$(ls -A "$HOME/homebrew/plugins" | grep -E '^\.(staging|old)\.')" ]
}

@test "install_plugin.sh installs a zip with plugin.json at the root (flat)" {
  run bash "$KIT_ROOT/scripts/install_plugin.sh" morwy/hltb-for-deck
  [ "$status" -eq 0 ]
  [ -f "$HOME/homebrew/plugins/hltb-for-deck/plugin.json" ]
  grep -q '"name": "hltb-for-deck"' "$HOME/homebrew/plugins/hltb-for-deck/plugin.json"
}

@test "install_plugin.sh prefers the repo-named zip among several assets (jq)" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  run bash "$KIT_ROOT/scripts/install_plugin.sh" multi/example
  [ "$status" -eq 0 ]
  # the repo-named asset (example.zip -> framegen fixture) was chosen, not
  # the first asset (unrelated-tool.zip -> no plugin.json, would fail)
  [ -f "$HOME/homebrew/plugins/example/plugin.json" ]
  grep -q '"name": "Decky-Framegen"' "$HOME/homebrew/plugins/example/plugin.json"
}

@test "install_plugin.sh prefers the repo-named zip among several assets (grep fallback)" {
  export STEAMOS_KIT_NO_JQ=1
  run bash "$KIT_ROOT/scripts/install_plugin.sh" multi/example
  [ "$status" -eq 0 ]
  [ -f "$HOME/homebrew/plugins/example/plugin.json" ]
  grep -q '"name": "Decky-Framegen"' "$HOME/homebrew/plugins/example/plugin.json"
}

@test "install_plugin.sh is idempotent: an installed plugin is skipped" {
  run bash "$KIT_ROOT/scripts/install_plugin.sh" xXJSONDeruloXx/Decky-Framegen
  [ "$status" -eq 0 ]
  run bash "$KIT_ROOT/scripts/install_plugin.sh" xXJSONDeruloXx/Decky-Framegen
  [ "$status" -eq 0 ]
  [[ "$output" == *"already installed"* ]]
}

@test "install_plugin.sh --force reinstalls a present plugin" {
  run bash "$KIT_ROOT/scripts/install_plugin.sh" xXJSONDeruloXx/Decky-Framegen
  [ "$status" -eq 0 ]
  printf 'stale\n' > "$HOME/homebrew/plugins/Decky-Framegen/stale.txt"
  run bash "$KIT_ROOT/scripts/install_plugin.sh" --force xXJSONDeruloXx/Decky-Framegen
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/homebrew/plugins/Decky-Framegen/stale.txt" ]
  [ -f "$HOME/homebrew/plugins/Decky-Framegen/plugin.json" ]
  [ -z "$(ls -A "$HOME/homebrew/plugins" | grep -E '^\.(staging|old)\.')" ]
}

@test "install_plugin.sh recovers from a partial install (no plugin.json)" {
  mkdir -p "$HOME/homebrew/plugins/Decky-Framegen"
  printf 'partial\n' > "$HOME/homebrew/plugins/Decky-Framegen/stale.txt"
  run bash "$KIT_ROOT/scripts/install_plugin.sh" xXJSONDeruloXx/Decky-Framegen
  [ "$status" -eq 0 ]
  [ -f "$HOME/homebrew/plugins/Decky-Framegen/plugin.json" ]
  [ ! -e "$HOME/homebrew/plugins/Decky-Framegen/stale.txt" ]
  [ -z "$(ls -A "$HOME/homebrew/plugins" | grep -E '^\.(staging|old)\.')" ]
}

@test "install_plugin.sh leaves no destination when the zip download fails" {
  export MOCK_CURL_FAIL_URL=mock.local
  run bash "$KIT_ROOT/scripts/install_plugin.sh" xXJSONDeruloXx/Decky-Framegen
  [ "$status" -ne 0 ]
  [[ "$output" == *"failed to download"* ]]
  [ ! -e "$HOME/homebrew/plugins/Decky-Framegen" ]
  [ ! -e "$HOME/homebrew" ]
}

@test "install_plugin.sh fails on an unknown repository" {
  run bash "$KIT_ROOT/scripts/install_plugin.sh" nobody/nothing
  [ "$status" -ne 0 ]
  [[ "$output" == *"cannot query"* ]]
  [ ! -e "$HOME/homebrew/plugins/nothing" ]
}

@test "install_plugin.sh fails when the latest release has no zip asset" {
  run bash "$KIT_ROOT/scripts/install_plugin.sh" nozip/example
  [ "$status" -ne 0 ]
  [[ "$output" == *"no .zip asset"* ]]
}

@test "install_plugin.sh fails cleanly when the zip contains no plugin.json" {
  run bash "$KIT_ROOT/scripts/install_plugin.sh" bad/plugin
  [ "$status" -ne 0 ]
  [[ "$output" == *"no plugin.json found"* ]]
  [ ! -e "$HOME/homebrew/plugins/plugin" ]
  [ -z "$(ls -A "$HOME/homebrew/plugins" 2>/dev/null | grep -E '^\.(staging|old)\.')" ]
}

@test "install_plugin.sh rejects a malformed repository argument" {
  run bash "$KIT_ROOT/scripts/install_plugin.sh" JustAName
  [ "$status" -ne 0 ]
  [[ "$output" == *"expected <owner/repo>"* ]]
}

@test "install_plugin.sh never puts GITHUB_TOKEN in the process arguments" {
  export GITHUB_TOKEN=secret-test-token
  run bash "$KIT_ROOT/scripts/install_plugin.sh" xXJSONDeruloXx/Decky-Framegen
  [ "$status" -eq 0 ]
  [ -f "$HOME/homebrew/plugins/Decky-Framegen/plugin.json" ]
  ! grep -q 'secret-test-token' "$MOCK_CALLS_LOG"
}

@test "install_plugin.sh --dry-run (DRY_RUN=1) writes nothing" {
  export DRY_RUN=1
  run bash "$KIT_ROOT/scripts/install_plugin.sh" xXJSONDeruloXx/Decky-Framegen
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run] would install plugin"* ]]
  [ ! -e "$HOME/homebrew" ]
}
