#!/usr/bin/env bats
# Tests for scripts/install_moonlight.sh: nominal install from flathub,
# idempotence, --force, dry-run without flatpak, sudo availability, flathub
# remote handling and install failures. Zero network: flatpak and sudo are
# mocked (see test_helper.bash).

load test_helper

setup() {
  setup_kit_env
}

@test "install_moonlight.sh installs Moonlight as a system flatpak from flathub" {
  run bash "$KIT_ROOT/scripts/install_moonlight.sh"
  [ "$status" -eq 0 ]
  [ -f "$MOCK_FLATPAK_STATE/installed/com.moonlight_stream.Moonlight" ]
  grep -qF 'flatpak install --system -y --noninteractive flathub com.moonlight_stream.Moonlight' "$MOCK_CALLS_LOG"
  [[ "$output" == *"Moonlight installed"* ]]
}

@test "install_moonlight.sh skips when Moonlight is already installed (idempotent)" {
  touch "$MOCK_FLATPAK_STATE/installed/com.moonlight_stream.Moonlight"
  run bash "$KIT_ROOT/scripts/install_moonlight.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"already installed"* ]]
  ! grep -q '^flatpak install' "$MOCK_CALLS_LOG"
}

@test "install_moonlight.sh --force reinstalls over an existing install" {
  touch "$MOCK_FLATPAK_STATE/installed/com.moonlight_stream.Moonlight"
  run bash "$KIT_ROOT/scripts/install_moonlight.sh" --force
  [ "$status" -eq 0 ]
  grep -qF 'flatpak install --system -y --noninteractive --reinstall flathub com.moonlight_stream.Moonlight' "$MOCK_CALLS_LOG"
}

@test "install_moonlight.sh dry-run works without flatpak in PATH" {
  # Dry-run must never fail on the environment: strict PATH with only bash
  # and dirname symlinked (same pattern as the Nova dry-run test), so no
  # flatpak can be found even on a machine that has it in /usr/bin.
  local bin="$BATS_TEST_TMPDIR/no-flatpak-bin"
  mkdir -p "$bin"
  ln -s "$(command -v bash)" "$bin/bash"
  ln -s "$(command -v dirname)" "$bin/dirname"
  run env PATH="$bin" DRY_RUN=1 bash "$KIT_ROOT/scripts/install_moonlight.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run] would install Moonlight"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.moonlight_stream.Moonlight" ]
}

@test "install_moonlight.sh exits 2 when sudo is unavailable" {
  export MOCK_SUDO_FAIL=1
  run bash "$KIT_ROOT/scripts/install_moonlight.sh" < /dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"Skipping the Moonlight installation"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.moonlight_stream.Moonlight" ]
  ! grep -q '^flatpak install' "$MOCK_CALLS_LOG"
}

@test "install_moonlight.sh dies when the flathub remote is missing" {
  export MOCK_FLATPAK_REMOTES=""
  run bash "$KIT_ROOT/scripts/install_moonlight.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"flatpak remote 'flathub' is not configured"* ]]
  [[ "$output" == *"flatpak remote-add"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.moonlight_stream.Moonlight" ]
}

@test "install_moonlight.sh MOONLIGHT_REMOTE override checks that remote, not flathub" {
  # flathub absent but the custom remote present: the install must proceed.
  export MOONLIGHT_REMOTE=myremote
  export MOCK_FLATPAK_REMOTES="myremote"
  run bash "$KIT_ROOT/scripts/install_moonlight.sh"
  [ "$status" -eq 0 ]
  grep -qF 'flatpak install --system -y --noninteractive myremote com.moonlight_stream.Moonlight' "$MOCK_CALLS_LOG"
}

@test "install_moonlight.sh MOONLIGHT_REMOTE override dies when that remote is missing" {
  # flathub present but the custom remote absent: the guard must name the
  # custom remote, not flathub.
  export MOONLIGHT_REMOTE=myremote
  export MOCK_FLATPAK_REMOTES="flathub"
  run bash "$KIT_ROOT/scripts/install_moonlight.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"flatpak remote 'myremote' is not configured"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.moonlight_stream.Moonlight" ]
}

@test "install_moonlight.sh dies when the flatpak install fails" {
  export MOCK_FLATPAK_INSTALL_FAIL=1
  run bash "$KIT_ROOT/scripts/install_moonlight.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"the flatpak install of Moonlight failed"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.moonlight_stream.Moonlight" ]
}

@test "install_moonlight.sh dies when the install finishes without Moonlight installed" {
  export MOCK_FLATPAK_INSTALL_NO_MARK=1
  run bash "$KIT_ROOT/scripts/install_moonlight.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"finished but com.moonlight_stream.Moonlight is not installed"* ]]
}
