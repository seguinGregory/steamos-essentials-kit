#!/usr/bin/env bats
# Tests for scripts/install_nova.sh: nominal install from the latest stable
# release, sha256 verification (refusal on mismatch), idempotence, --force,
# pinned NOVA_VERSION, runtime/flathub handling, sudo availability, download
# failures, the grep fallback, token handling and dry-run. Zero network:
# curl and flatpak are mocked (see test_helper.bash).

load test_helper

setup() {
  setup_kit_env
}

@test "install_nova.sh installs the latest stable release as a system flatpak" {
  run bash "$KIT_ROOT/scripts/install_nova.sh"
  [ "$status" -eq 0 ]
  [ -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
  [[ "$output" == *"Nova release: v1.5.0.1"* ]]
  [[ "$output" == *"verifying the sha256 checksum"* ]]
  # the checksum asset was downloaded and the install went through sudo --system
  grep -qF 'Nova-Linux-x86_64-alpha.flatpak.sha256' "$MOCK_CALLS_LOG"
  grep -qF 'flatpak install --system -y --noninteractive' "$MOCK_CALLS_LOG"
  # the missing KDE runtime was pulled from flathub by the install
  [ -f "$MOCK_FLATPAK_STATE/installed/org.kde.Platform__6.10" ]
}

@test "install_nova.sh refuses to install when the sha256 does not match" {
  export MOCK_NOVA_SHA256="0000000000000000000000000000000000000000000000000000000000000000  Nova-Linux-x86_64-alpha.flatpak"
  run bash "$KIT_ROOT/scripts/install_nova.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"sha256 mismatch"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
  ! grep -q '^flatpak install' "$MOCK_CALLS_LOG"
}

@test "install_nova.sh skips when Nova is already installed (idempotent)" {
  touch "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova"
  run bash "$KIT_ROOT/scripts/install_nova.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"already installed"* ]]
  # no download, no install
  ! grep -q '^curl ' "$MOCK_CALLS_LOG"
  ! grep -q '^flatpak install' "$MOCK_CALLS_LOG"
}

@test "install_nova.sh --force reinstalls over an existing install" {
  touch "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova"
  run bash "$KIT_ROOT/scripts/install_nova.sh" --force
  [ "$status" -eq 0 ]
  grep -qF 'flatpak install --system -y --noninteractive --reinstall' "$MOCK_CALLS_LOG"
}

@test "install_nova.sh NOVA_VERSION pins an exact release without the API" {
  export NOVA_VERSION=1.5.0.1
  run bash "$KIT_ROOT/scripts/install_nova.sh"
  [ "$status" -eq 0 ]
  grep -qF 'github.com/papi-ux/nova/releases/download/v1.5.0.1/Nova-Linux-x86_64-alpha.flatpak' "$MOCK_CALLS_LOG"
  ! grep -q 'api.github.com' "$MOCK_CALLS_LOG"
}

@test "install_nova.sh NOVA_VERSION accepts a leading v" {
  export NOVA_VERSION=v1.5.0.1
  run bash "$KIT_ROOT/scripts/install_nova.sh"
  [ "$status" -eq 0 ]
  grep -qF 'releases/download/v1.5.0.1/Nova-Linux-x86_64-alpha.flatpak' "$MOCK_CALLS_LOG"
  ! grep -q 'api.github.com' "$MOCK_CALLS_LOG"
}

@test "install_nova.sh lets flatpak fetch the KDE runtime from flathub when missing" {
  export MOCK_FLATPAK_NO_RUNTIME=1
  run bash "$KIT_ROOT/scripts/install_nova.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"will fetch it from flathub"* ]]
}

@test "install_nova.sh dies with a clear instruction when the flathub remote is missing" {
  export MOCK_FLATPAK_NO_RUNTIME=1
  export MOCK_FLATPAK_REMOTES=""
  run bash "$KIT_ROOT/scripts/install_nova.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"remote-add --if-not-exists flathub"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
}

@test "install_nova.sh skips with a warning when sudo is unavailable (exit 2)" {
  export MOCK_SUDO_FAIL=1
  run bash "$KIT_ROOT/scripts/install_nova.sh"
  [ "$status" -eq 2 ]
  [[ "$output" == *"Skipping the Nova installation"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
}

@test "install_nova.sh fails loudly when the bundle download fails" {
  export MOCK_CURL_FAIL_URL=mock.local
  run bash "$KIT_ROOT/scripts/install_nova.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"failed to download"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
}

@test "install_nova.sh fails when the latest release has no checksum asset" {
  # A release that publishes the bundle without its .sha256: refused.
  export NOVA_REPO=papi-ux/nova-no-sha
  run bash "$KIT_ROOT/scripts/install_nova.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"no Nova-Linux-x86_64-alpha.flatpak.sha256 asset"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
}

@test "install_nova.sh works without jq (grep fallback)" {
  export STEAMOS_KIT_NO_JQ=1
  run bash "$KIT_ROOT/scripts/install_nova.sh"
  [ "$status" -eq 0 ]
  [ -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
  [[ "$output" == *"Nova release: v1.5.0.1"* ]]
}

@test "install_nova.sh never puts GITHUB_TOKEN in the process arguments" {
  export GITHUB_TOKEN=secret-test-token
  run bash "$KIT_ROOT/scripts/install_nova.sh"
  [ "$status" -eq 0 ]
  [ -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
  ! grep -q 'secret-test-token' "$MOCK_CALLS_LOG"
}

@test "install_nova.sh --dry-run (DRY_RUN=1) writes nothing and downloads nothing" {
  export DRY_RUN=1
  run bash "$KIT_ROOT/scripts/install_nova.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run] would install Nova"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
  ! grep -q '^curl ' "$MOCK_CALLS_LOG"
  ! grep -q '^flatpak install' "$MOCK_CALLS_LOG"
}

@test "install_nova.sh --dry-run works without flatpak in PATH" {
  # Restricted PATH with only the tools needed before the dry-run check:
  # no flatpak, no curl, no mocks at all.
  local bin="$BATS_TEST_TMPDIR/no-flatpak-bin"
  mkdir -p "$bin"
  ln -s "$(command -v bash)" "$bin/bash"
  ln -s "$(command -v dirname)" "$bin/dirname"
  run env PATH="$bin" DRY_RUN=1 bash "$KIT_ROOT/scripts/install_nova.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run] would install Nova"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
}

@test "install_nova.sh dies when the flatpak install fails" {
  export MOCK_FLATPAK_INSTALL_FAIL=1
  run bash "$KIT_ROOT/scripts/install_nova.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"the flatpak install of Nova failed"* ]]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
}

@test "install_nova.sh dies when the install finishes without Nova being installed" {
  export MOCK_FLATPAK_INSTALL_NO_MARK=1
  run bash "$KIT_ROOT/scripts/install_nova.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"finished but com.papi_ux.Nova is not installed"* ]]
}

@test "mock flatpak install refuses a bundle file that does not exist" {
  # Sanity check of the mock itself (C4): a real flatpak fails the same way.
  run flatpak install --system -y "$BATS_TEST_TMPDIR/no-such-bundle.flatpak"
  [ "$status" -eq 1 ]
  [ ! -f "$MOCK_FLATPAK_STATE/installed/com.papi_ux.Nova" ]
}
