#!/usr/bin/env bats
# Tests for uninstall.sh: removal of the kit files and plugins, --purge-decky,
# dry-run, idempotence, --target and the rm -rf safety guard.

load test_helper

setup() {
  setup_kit_env
}

@test "uninstall.sh --purge-decky restores the initial state" {
  # Snapshot the (empty) home before installing anything.
  cp -r "$HOME" "$BATS_TEST_TMPDIR/home.before"
  # No --nova: this test checks the Decky purge, not Nova (whose Steam
  # shortcut deliberately survives an uninstall, see README "Limites").
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  run bash "$KIT_ROOT/uninstall.sh" -y --purge-decky
  [ "$status" -eq 0 ]
  [ ! -e "$STEAMOS_KIT_OPT_DIR" ]
  [ ! -e "$HOME/homebrew" ]
  run diff -r "$BATS_TEST_TMPDIR/home.before" "$HOME"
  [ "$status" -eq 0 ]
}

@test "uninstall.sh keeps Decky Loader without --purge-decky" {
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  run bash "$KIT_ROOT/uninstall.sh" -y
  [ "$status" -eq 0 ]
  [ ! -e "$STEAMOS_KIT_OPT_DIR" ]
  [ ! -e "$HOME/homebrew/plugins/Decky-Framegen" ]
  [ ! -e "$HOME/homebrew/plugins/hltb-for-deck" ]
  [ -f "$HOME/homebrew/services/PluginLoader" ]
  [[ "$output" == *"--purge-decky"* ]]
}

@test "uninstall.sh is idempotent: a second run is a no-op" {
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  run bash "$KIT_ROOT/uninstall.sh" -y --purge-decky
  [ "$status" -eq 0 ]
  run bash "$KIT_ROOT/uninstall.sh" -y --purge-decky
  [ "$status" -eq 0 ]
  [[ "$output" == *"no kit installation found"* ]]
}

@test "uninstall.sh --dry-run writes nothing" {
  run bash "$KIT_ROOT/install.sh" -y
  [ "$status" -eq 0 ]
  run bash "$KIT_ROOT/uninstall.sh" --dry-run -y --purge-decky
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run]"* ]]
  [ -d "$STEAMOS_KIT_OPT_DIR" ]
  [ -d "$HOME/homebrew/plugins/Decky-Framegen" ]
  [ -f "$HOME/homebrew/services/PluginLoader" ]
}

@test "uninstall.sh --target runs uninstall.sh on the target over ssh" {
  run bash "$KIT_ROOT/uninstall.sh" --target deck@mock-host -y --purge-decky
  [ "$status" -eq 0 ]
  grep -qF "ssh deck@mock-host cd '/tmp/steamos-essentials-kit.MOCK12' && bash './uninstall.sh' -y --purge-decky" "$MOCK_CALLS_LOG"
}

@test "uninstall.sh refuses to rm -rf \$HOME or a non-kit directory" {
  run env STEAMOS_KIT_OPT_DIR="$HOME" bash "$KIT_ROOT/uninstall.sh" -y
  [ "$status" -eq 1 ]
  [[ "$output" == *"refusing to remove"* ]]
  [ -d "$HOME" ]
  mkdir -p "$BATS_TEST_TMPDIR/random-dir"
  run env STEAMOS_KIT_OPT_DIR="$BATS_TEST_TMPDIR/random-dir" bash "$KIT_ROOT/uninstall.sh" -y
  [ "$status" -eq 1 ]
  [[ "$output" == *"expected a */steamos-essentials-kit directory"* ]]
  [ -d "$BATS_TEST_TMPDIR/random-dir" ]
}

@test "uninstall.sh --purge-nova removes the Nova flatpak" {
  run bash "$KIT_ROOT/install.sh" -y --nova
  [ "$status" -eq 0 ]
  run bash "$KIT_ROOT/uninstall.sh" -y --purge-nova
  [ "$status" -eq 0 ]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
  grep -qF 'flatpak uninstall --system -y com.papi_ux.Nova' "$MOCK_CALLS_LOG"
  # the Steam shortcut is deliberately left in place (documented limit)
  [[ "$output" == *"shortcut"* ]]
}

@test "uninstall.sh keeps Nova without --purge-nova" {
  run bash "$KIT_ROOT/install.sh" -y --nova
  [ "$status" -eq 0 ]
  run bash "$KIT_ROOT/uninstall.sh" -y
  [ "$status" -eq 0 ]
  [ -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
  [[ "$output" == *"Nova kept installed"* ]]
}

@test "uninstall.sh --purge-nova is a no-op when Nova is not installed" {
  run bash "$KIT_ROOT/uninstall.sh" -y --purge-nova
  [ "$status" -eq 0 ]
  [[ "$output" == *"Nova is not installed — nothing to purge"* ]]
}

@test "uninstall.sh --purge-nova warns when the flatpak uninstall fails" {
  run bash "$KIT_ROOT/install.sh" -y --nova
  [ "$status" -eq 0 ]
  export MOCK_FLATPAK_UNINSTALL_FAIL=1
  run bash "$KIT_ROOT/uninstall.sh" -y --purge-nova
  [ "$status" -eq 0 ]
  [[ "$output" == *"flatpak uninstall failed"* ]]
  [[ "$output" == *"finish manually: sudo flatpak uninstall"* ]]
  # the flatpak is still installed
  [ -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
}

@test "uninstall.sh --purge-moonlight removes the Moonlight flatpak" {
  run bash "$KIT_ROOT/install.sh" -y --moonlight
  [ "$status" -eq 0 ]
  run bash "$KIT_ROOT/uninstall.sh" -y --purge-moonlight
  [ "$status" -eq 0 ]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.moonlight_stream.Moonlight" ]
  grep -qF 'flatpak uninstall --system -y com.moonlight_stream.Moonlight' "$MOCK_CALLS_LOG"
}

@test "uninstall.sh keeps Moonlight without --purge-moonlight" {
  run bash "$KIT_ROOT/install.sh" -y --moonlight
  [ "$status" -eq 0 ]
  run bash "$KIT_ROOT/uninstall.sh" -y
  [ "$status" -eq 0 ]
  [ -f "$MOCK_FLATPAK_STATE/installed/com.moonlight_stream.Moonlight" ]
  [[ "$output" == *"Moonlight kept installed"* ]]
}

@test "uninstall.sh --purge-moonlight is a no-op when Moonlight is not installed" {
  run bash "$KIT_ROOT/uninstall.sh" -y --purge-moonlight
  [ "$status" -eq 0 ]
  [[ "$output" == *"Moonlight is not installed — nothing to purge"* ]]
}

@test "uninstall.sh --purge-moonlight warns when the flatpak uninstall fails" {
  run bash "$KIT_ROOT/install.sh" -y --moonlight
  [ "$status" -eq 0 ]
  export MOCK_FLATPAK_UNINSTALL_FAIL=1
  run bash "$KIT_ROOT/uninstall.sh" -y --purge-moonlight
  [ "$status" -eq 0 ]
  [[ "$output" == *"flatpak uninstall failed"* ]]
  [[ "$output" == *"finish manually: sudo flatpak uninstall"* ]]
  # the flatpak is still installed
  [ -f "$MOCK_FLATPAK_STATE/installed/com.moonlight_stream.Moonlight" ]
}
