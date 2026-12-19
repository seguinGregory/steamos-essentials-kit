#!/usr/bin/env bats
# Unit tests for lib/common.sh helpers: run/dry-run, install_file
# idempotence, read_plugins parsing, opt_dir resolution and confirm.
#
# common.sh is sourced inside `bash -c` subshells on purpose: its `run`
# helper would otherwise shadow the bats `run` keyword in this file.

load test_helper

setup() {
  setup_kit_env
}

@test "run executes the command when DRY_RUN=0" {
  run bash -c "source '$KIT_ROOT/lib/common.sh'; DRY_RUN=0; run touch '$BATS_TEST_TMPDIR/touched'"
  [ "$status" -eq 0 ]
  [ -e "$BATS_TEST_TMPDIR/touched" ]
}

@test "run only prints the command when DRY_RUN=1" {
  run bash -c "source '$KIT_ROOT/lib/common.sh'; DRY_RUN=1; run touch '$BATS_TEST_TMPDIR/touched'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run] would execute: touch"* ]]
  [ ! -e "$BATS_TEST_TMPDIR/touched" ]
}

@test "install_file copies, then reports unchanged, then updates" {
  printf 'v1\n' > "$BATS_TEST_TMPDIR/src"
  run bash -c "source '$KIT_ROOT/lib/common.sh'; DRY_RUN=0; install_file '$BATS_TEST_TMPDIR/src' '$BATS_TEST_TMPDIR/dst/sub/file'"
  [ "$status" -eq 0 ]
  [ -f "$BATS_TEST_TMPDIR/dst/sub/file" ]
  run bash -c "source '$KIT_ROOT/lib/common.sh'; DRY_RUN=0; install_file '$BATS_TEST_TMPDIR/src' '$BATS_TEST_TMPDIR/dst/sub/file'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"unchanged: "* ]]
  printf 'v2\n' > "$BATS_TEST_TMPDIR/src"
  run bash -c "source '$KIT_ROOT/lib/common.sh'; DRY_RUN=0; install_file '$BATS_TEST_TMPDIR/src' '$BATS_TEST_TMPDIR/dst/sub/file'"
  [ "$status" -eq 0 ]
  grep -q 'v2' "$BATS_TEST_TMPDIR/dst/sub/file"
}

@test "install_file writes nothing when DRY_RUN=1" {
  printf 'v1\n' > "$BATS_TEST_TMPDIR/src"
  run bash -c "source '$KIT_ROOT/lib/common.sh'; DRY_RUN=1; install_file '$BATS_TEST_TMPDIR/src' '$BATS_TEST_TMPDIR/dst/file'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run]"* ]]
  [ ! -e "$BATS_TEST_TMPDIR/dst" ]
}

@test "install_file honors the mode argument and fixes a wrong mode" {
  printf 'v1\n' > "$BATS_TEST_TMPDIR/src"
  run bash -c "source '$KIT_ROOT/lib/common.sh'; DRY_RUN=0; install_file '$BATS_TEST_TMPDIR/src' '$BATS_TEST_TMPDIR/dst/tool' 0755"
  [ "$status" -eq 0 ]
  [ -x "$BATS_TEST_TMPDIR/dst/tool" ]
  # same content, wrong mode: the mode is fixed even though content is unchanged
  chmod 0644 "$BATS_TEST_TMPDIR/dst/tool"
  run bash -c "source '$KIT_ROOT/lib/common.sh'; DRY_RUN=0; install_file '$BATS_TEST_TMPDIR/src' '$BATS_TEST_TMPDIR/dst/tool' 0755"
  [ "$status" -eq 0 ]
  [[ "$output" == *"unchanged: "* ]]
  [ -x "$BATS_TEST_TMPDIR/dst/tool" ]
}

@test "read_plugins parses the kit plugins.list" {
  run bash -c "source '$KIT_ROOT/lib/common.sh'; read_plugins '$KIT_ROOT/config/plugins.list'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"xXJSONDeruloXx/Decky-Framegen|on|Decky-Framegen"* ]]
  [[ "$output" == *"morwy/hltb-for-deck|on|hltb-for-deck"* ]]
  [[ "$output" == *"SteamGridDB/decky-steamgriddb|off|decky-steamgriddb"* ]]
  [[ "$output" == *"EmuDeck/TabMaster|off|TabMaster"* ]]
  # comments and blank lines are skipped: exactly 4 entries
  [ "$(printf '%s\n' "$output" | grep -c '|')" -eq 4 ]
}

@test "read_plugins skips comments, blank lines and trims whitespace" {
  local list="$BATS_TEST_TMPDIR/plugins.list"
  printf '# comment\n\n  owner/repo | on | description with spaces\n' > "$list"
  run bash -c "source '$KIT_ROOT/lib/common.sh'; read_plugins '$list'"
  [ "$status" -eq 0 ]
  [ "$output" = "owner/repo|on|repo" ]
}

@test "read_plugins warns on an invalid state and treats it as off" {
  local list="$BATS_TEST_TMPDIR/plugins.list"
  printf 'owner/repo|maybe|a description\nother/project|on|another\n' > "$list"
  run bash -c "source '$KIT_ROOT/lib/common.sh'; read_plugins '$list'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"invalid state 'maybe' for owner/repo"* ]]
  [[ "$output" == *"owner/repo|maybe|repo"* ]]
  [[ "$output" == *"other/project|on|project"* ]]
}

@test "opt_dir honors STEAMOS_KIT_OPT_DIR" {
  run bash -c "source '$KIT_ROOT/lib/common.sh'; opt_dir"
  [ "$status" -eq 0 ]
  [ "$output" = "$STEAMOS_KIT_OPT_DIR" ]
}

@test "opt_dir falls back to ~/.local/share when /opt is not writable" {
  if [ -w /opt ] || [ -e /opt/steamos-essentials-kit ]; then
    skip "/opt is writable on this machine"
  fi
  run bash -c "source '$KIT_ROOT/lib/common.sh'; unset STEAMOS_KIT_OPT_DIR; opt_dir"
  [ "$status" -eq 0 ]
  [[ "$output" == *"$HOME/.local/share/steamos-essentials-kit"* ]]
  [[ "$output" == *"not writable without root"* ]]
}

@test "confirm returns 0 without prompting when ASSUME_YES=1" {
  run bash -c "source '$KIT_ROOT/lib/common.sh'; ASSUME_YES=1; confirm 'Proceed?'"
  [ "$status" -eq 0 ]
}

@test "confirm returns 1 when the answer is no" {
  run bash -c "source '$KIT_ROOT/lib/common.sh'; printf 'n\n' | confirm 'Proceed?'"
  [ "$status" -eq 1 ]
}

@test "confirm returns 0 when the answer is yes" {
  run bash -c "source '$KIT_ROOT/lib/common.sh'; printf 'y\n' | confirm 'Proceed?'"
  [ "$status" -eq 0 ]
}
