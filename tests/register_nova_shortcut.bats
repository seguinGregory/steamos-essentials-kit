#!/usr/bin/env bats
# Tests for scripts/register_nova_shortcut.sh: nominal registration via the
# official Nova mechanism, shortcuts.vdf backup, refusal while Steam runs,
# idempotence, --force, missing install, graphical session resolution
# (SSH / no session), registration failure and dry-run. Zero network:
# flatpak and pgrep are mocked (see test_helper.bash).

load test_helper

setup() {
  setup_kit_env
  # Nova installed, Steam closed. setup_kit_env unsets DISPLAY and points
  # STEAMOS_KIT_XDG_RUNTIME_DIR at an existing temporary directory, so the
  # script takes the "SSH session" path (assumes DISPLAY=:0) deterministically.
  touch "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova"
}

@test "register_nova_shortcut.sh registers the shortcut and backs up shortcuts.vdf" {
  # Pre-existing shortcuts.vdf (another shortcut already there).
  mkdir -p "$STEAM_USERDATA_DIR/user1/config"
  printf 'OtherGame\n' > "$STEAM_USERDATA_DIR/user1/config/shortcuts.vdf"
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"backing up"* ]]
  [[ "$output" == *"Nova shortcut registered"* ]]
  # Nova appended to the existing file...
  grep -q 'com.papi_ux.Nova' "$STEAM_USERDATA_DIR/user1/config/shortcuts.vdf"
  # ...and the backup (fixed name, latest only) holds the original content,
  # taken before the operation.
  local bak="$STEAM_USERDATA_DIR/user1/config/shortcuts.vdf.bak-steamos-kit"
  [ -f "$bak" ]
  grep -q 'OtherGame' "$bak"
  ! grep -q 'com.papi_ux.Nova' "$bak"
  grep -qF 'flatpak run com.papi_ux.Nova --register-steam-shortcut' "$MOCK_CALLS_LOG"
}

@test "register_nova_shortcut.sh keeps only the latest backup (fixed name, no accumulation)" {
  mkdir -p "$STEAM_USERDATA_DIR/user1/config"
  printf 'OtherGame\n' > "$STEAM_USERDATA_DIR/user1/config/shortcuts.vdf"
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh" --force
  [ "$status" -eq 0 ]
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh" --force
  [ "$status" -eq 0 ]
  # exactly one backup file, no timestamped accumulation
  [ "$(ls "$STEAM_USERDATA_DIR/user1/config/" | grep -c 'bak-steamos-kit')" -eq 1 ]
  [ -f "$STEAM_USERDATA_DIR/user1/config/shortcuts.vdf.bak-steamos-kit" ]
}

@test "register_nova_shortcut.sh creates shortcuts.vdf when none exists yet" {
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"no shortcuts.vdf found"* ]]
  grep -q 'com.papi_ux.Nova' "$STEAM_USERDATA_DIR/mockuser/config/shortcuts.vdf"
}

@test "register_nova_shortcut.sh refuses cleanly while Steam is running" {
  export MOCK_STEAM_RUNNING=1
  mkdir -p "$STEAM_USERDATA_DIR/user1/config"
  printf 'OtherGame\n' > "$STEAM_USERDATA_DIR/user1/config/shortcuts.vdf"
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Steam is running"* ]]
  [[ "$output" == *"close it completely first"* ]]
  # shortcuts.vdf untouched, Nova never ran, no backup written
  ! grep -q 'com.papi_ux.Nova' "$STEAM_USERDATA_DIR/user1/config/shortcuts.vdf"
  ! grep -q '^flatpak run' "$MOCK_CALLS_LOG"
  [ ! -e "$STEAM_USERDATA_DIR/user1/config/shortcuts.vdf.bak-steamos-kit" ]
}

@test "register_nova_shortcut.sh is idempotent: an existing Nova shortcut is skipped" {
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh"
  [ "$status" -eq 0 ]
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"already present"* ]]
  # Nova was only run once
  [ "$(grep -c '^flatpak run' "$MOCK_CALLS_LOG")" -eq 1 ]
}

@test "register_nova_shortcut.sh --force re-registers an existing shortcut" {
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh"
  [ "$status" -eq 0 ]
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh" --force
  [ "$status" -eq 0 ]
  [ "$(grep -c '^flatpak run' "$MOCK_CALLS_LOG")" -eq 2 ]
}

@test "register_nova_shortcut.sh fails when Nova is not installed" {
  rm -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova"
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"is not installed"* ]]
  ! grep -q '^flatpak run' "$MOCK_CALLS_LOG"
}

@test "register_nova_shortcut.sh works over SSH by assuming the local session" {
  # setup_kit_env unsets DISPLAY: the script must warn and assume DISPLAY=:0
  # with the per-user runtime directory.
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"DISPLAY is not set"* ]]
  grep -q 'com.papi_ux.Nova' "$STEAM_USERDATA_DIR/mockuser/config/shortcuts.vdf"
}

@test "register_nova_shortcut.sh dies honestly when no graphical session is reachable" {
  export STEAMOS_KIT_XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/does-not-exist"
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"no graphical session detected"* ]]
  [[ "$output" == *"Desktop Mode"* ]]
  ! grep -q '^flatpak run' "$MOCK_CALLS_LOG"
}

@test "register_nova_shortcut.sh fails with a Desktop Mode instruction when Nova cannot register" {
  export MOCK_FLATPAK_RUN_FAIL=1
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Desktop Mode terminal"* ]]
}

@test "register_nova_shortcut.sh warns when the shortcut is not detected afterwards" {
  export MOCK_FLATPAK_REGISTER_NOWRITE=1
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"not detected in shortcuts.vdf"* ]]
}

@test "register_nova_shortcut.sh --dry-run (DRY_RUN=1) writes nothing" {
  export DRY_RUN=1
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run] would run: flatpak run com.papi_ux.Nova --register-steam-shortcut"* ]]
  [ ! -e "$STEAM_USERDATA_DIR" ]
  ! grep -q '^flatpak run' "$MOCK_CALLS_LOG"
}

@test "register_nova_shortcut.sh does not mistake another game (Nova Drift) for the Nova shortcut" {
  # A shortcuts.vdf mentioning "Nova Drift" but not the Nova app id must NOT
  # trigger the idempotent skip (false positive fixed: only the app id counts).
  mkdir -p "$STEAM_USERDATA_DIR/user1/config"
  printf 'AppName\nNova Drift\nExe\nflatpak run org.example.NovaDrift\n' > "$STEAM_USERDATA_DIR/user1/config/shortcuts.vdf"
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Nova shortcut registered"* ]]
  [[ "$output" != *"already present"* ]]
  grep -q 'com.papi_ux.Nova' "$STEAM_USERDATA_DIR/user1/config/shortcuts.vdf"
}

@test "register_nova_shortcut.sh detects Steam via the reaper process too" {
  # Only the reaper process is present (MOCK_PGREP_MATCH): the broadened
  # steam_running detection must still refuse.
  export MOCK_PGREP_MATCH=reaper
  run bash "$KIT_ROOT/scripts/register_nova_shortcut.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Steam is running"* ]]
  ! grep -q '^flatpak run' "$MOCK_CALLS_LOG"
}
