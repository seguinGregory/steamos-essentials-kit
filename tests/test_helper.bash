# Shared test helper for the steamos-essentials-kit bats suite.
# Loaded with: load test_helper
#
# setup_kit_env isolates every test: temporary HOME, temporary kit install
# directory, fake SteamOS os-release, and mock binaries (curl, sudo,
# systemctl, ssh, rsync, chown) prepended to PATH so that no test ever
# touches the real system or the network.
#
# The mocks are pilotable through environment variables:
#   MOCK_SUDO_FAIL=1             mock sudo always fails (no passwordless sudo)
#   MOCK_CHOWN_FAIL=1            mock chown fails (operation not permitted)
#   MOCK_SYSTEMCTL_RESTART_FAIL=1  mock systemctl restart/start fails
#   MOCK_SSH_FAIL_MKTEMP=1       the ssh mktemp probe fails
#   MOCK_SSH_MKTEMP_OUTPUT=...   custom stdout for the mktemp probe (motd test)
#   MOCK_SSH_REMOTE_RC=N         the remote script execution exits with N
#   MOCK_RSYNC_FAIL=1            mock rsync fails
#   MOCK_CURL_FAIL_URL=SUBSTR    mock curl fails for URLs containing SUBSTR

KIT_ROOT=$(cd "$BATS_TEST_DIRNAME/.." && pwd)

setup_kit_env() {
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  # The path must match */steamos-essentials-kit: uninstall.sh refuses to
  # rm -rf anything else.
  export STEAMOS_KIT_OPT_DIR="$BATS_TEST_TMPDIR/opt/steamos-essentials-kit"
  export OS_RELEASE_FILE="$BATS_TEST_TMPDIR/os-release"
  printf 'ID=steamos\nPRETTY_NAME="SteamOS 3.5 (mock)"\n' > "$OS_RELEASE_FILE"
  export MOCK_SYSTEMCTL_STATE="$BATS_TEST_TMPDIR/systemctl-state"
  mkdir -p "$MOCK_SYSTEMCTL_STATE"
  export MOCK_CALLS_LOG="$BATS_TEST_TMPDIR/calls.log"
  : > "$MOCK_CALLS_LOG"
  export MOCK_FIXTURES="$BATS_TEST_DIRNAME/fixtures"
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  write_mocks "$BATS_TEST_TMPDIR/bin"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

write_mocks() {
  local bindir=$1

  # Mock curl: maps URLs to fixtures, mimics the GitHub API for the repos
  # used by the suite, and fails like curl -f does on unknown URLs. Logs its
  # arguments so tests can assert that secrets never appear in argv.
  cat > "$bindir/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'curl %s\n' "$*" >> "$MOCK_CALLS_LOG"
out=""
url=""
prev=""
for arg in "$@"; do
  if [ "$prev" = "-o" ]; then
    out=$arg
  fi
  case "$arg" in
    http*) url=$arg ;;
  esac
  prev=$arg
done
# Drain stdin when a header is passed via -H @- (GITHUB_TOKEN path), so the
# writer does not get SIGPIPE.
case " $* " in
  *" @- "*) cat >/dev/null ;;
esac
if [ -n "${MOCK_CURL_FAIL_URL:-}" ]; then
  case "$url" in
    *"$MOCK_CURL_FAIL_URL"*)
      printf 'curl: (22) The requested URL returned error: 403 (mocked failure)\n' >&2
      exit 22
      ;;
  esac
fi
case "$url" in
  *decky-installer*)
    src="$MOCK_FIXTURES/fake-decky-installer.sh"
    ;;
  *api.github.com/repos/*/releases/latest)
    repo=$(printf '%s' "$url" | sed -E 's|.*/repos/([^/]+/[^/]+)/releases/latest|\1|')
    case "$repo" in
      xXJSONDeruloXx/Decky-Framegen)
        printf '%s\n' '{"tag_name":"v0.17","assets":[{"name":"Decky-Framegen.zip","browser_download_url":"https://mock.local/Decky-Framegen.zip"}]}'
        exit 0
        ;;
      morwy/hltb-for-deck)
        printf '%s\n' '{"tag_name":"v2.1.0","assets":[{"name":"hltb-for-deck.zip","browser_download_url":"https://mock.local/hltb-for-deck.zip"}]}'
        exit 0
        ;;
      multi/example)
        # Two zip assets: the repo-named one is listed second on purpose.
        printf '%s\n' '{"tag_name":"v1.0.0","assets":[{"name":"unrelated-tool.zip","browser_download_url":"https://mock.local/unrelated-tool.zip"},{"name":"example.zip","browser_download_url":"https://mock.local/example.zip"}]}'
        exit 0
        ;;
      nozip/example)
        printf '%s\n' '{"tag_name":"v1.0.0","assets":[{"name":"src.tar.gz","browser_download_url":"https://mock.local/src.tar.gz"}]}'
        exit 0
        ;;
      bad/plugin)
        # Single zip asset without any plugin.json inside.
        printf '%s\n' '{"tag_name":"v1.0.0","assets":[{"name":"plugin.zip","browser_download_url":"https://mock.local/bad-plugin.zip"}]}'
        exit 0
        ;;
      *)
        printf 'curl: (22) The requested URL returned error: 404\n' >&2
        exit 22
        ;;
    esac
    ;;
  *mock.local/Decky-Framegen.zip)
    src="$MOCK_FIXTURES/plugin-framegen.zip"
    ;;
  *mock.local/hltb-for-deck.zip)
    src="$MOCK_FIXTURES/plugin-hltb.zip"
    ;;
  *mock.local/example.zip)
    src="$MOCK_FIXTURES/plugin-framegen.zip"
    ;;
  *mock.local/unrelated-tool.zip)
    src="$MOCK_FIXTURES/no-plugin-json.zip"
    ;;
  *mock.local/bad-plugin.zip)
    src="$MOCK_FIXTURES/no-plugin-json.zip"
    ;;
  *)
    printf 'mock curl: unhandled URL %s\n' "$url" >&2
    exit 22
    ;;
esac
if [ -n "$out" ]; then
  cp "$src" "$out"
else
  cat "$src"
fi
EOF

  # Mock sudo: passwordless pass-through, unless MOCK_SUDO_FAIL=1.
  cat > "$bindir/sudo" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [ "${MOCK_SUDO_FAIL:-0}" = "1" ]; then
  printf 'sudo: a password is required (mocked)\n' >&2
  exit 1
fi
if [ "${1:-}" = "-n" ]; then
  shift
fi
exec "$@"
EOF

  # Mock systemctl: unit state lives in $MOCK_SYSTEMCTL_STATE as
  # <unit>.present / <unit>.active marker files; mutating calls are logged.
  # Leading flags (--user, --quiet, -q) are skipped before the command.
  cat > "$bindir/systemctl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
state=${MOCK_SYSTEMCTL_STATE:?}
while [ "$#" -gt 0 ]; do
  case "$1" in
    --user|--system|--quiet|-q) shift ;;
    *) break ;;
  esac
done
cmd=${1:-}
if [ "$#" -gt 0 ]; then
  shift
fi
unit=""
if [ "$#" -gt 0 ]; then
  unit="${!#}"
fi
case "$cmd" in
  is-active)
    [ -f "$state/$unit.active" ]
    ;;
  cat|status)
    [ -f "$state/$unit.present" ]
    ;;
  restart|start)
    printf '%s %s\n' "$cmd" "$unit" >> "$state/calls.log"
    if [ "${MOCK_SYSTEMCTL_RESTART_FAIL:-0}" = "1" ]; then
      printf 'mock systemctl: %s %s refused\n' "$cmd" "$unit" >&2
      exit 1
    fi
    if [ -f "$state/$unit.present" ]; then
      touch "$state/$unit.active"
    fi
    ;;
  stop|disable)
    printf '%s %s\n' "$cmd" "$unit" >> "$state/calls.log"
    rm -f "$state/$unit.active"
    ;;
  *)
    printf 'mock systemctl: unsupported command %s\n' "$cmd" >&2
    exit 1
    ;;
esac
EOF

  # Mock ssh: logs every call; answers the mktemp probe with a fake
  # directory; the remote script execution exits with MOCK_SSH_REMOTE_RC.
  cat > "$bindir/ssh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'ssh %s\n' "$*" >> "$MOCK_CALLS_LOG"
case "$*" in
  *"mktemp -d"*)
    if [ "${MOCK_SSH_FAIL_MKTEMP:-0}" = "1" ]; then
      exit 1
    fi
    printf '%s\n' "${MOCK_SSH_MKTEMP_OUTPUT:-/tmp/steamos-essentials-kit.MOCK12}"
    ;;
  *"rm -rf"*)
    exit 0
    ;;
  *)
    exit "${MOCK_SSH_REMOTE_RC:-0}"
    ;;
esac
EOF

  # Mock rsync: logs every call, fails when MOCK_RSYNC_FAIL=1.
  cat > "$bindir/rsync" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'rsync %s\n' "$*" >> "$MOCK_CALLS_LOG"
if [ "${MOCK_RSYNC_FAIL:-0}" = "1" ]; then
  exit 1
fi
exit 0
EOF

  # Mock chown: a real chown needs root, which tests do not have. Simulate a
  # successful root chown by making the target path user-writable instead,
  # and log the call so tests can assert it happened. Fails when
  # MOCK_CHOWN_FAIL=1.
  cat > "$bindir/chown" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'chown %s\n' "$*" >> "$MOCK_CALLS_LOG"
if [ "${MOCK_CHOWN_FAIL:-0}" = "1" ]; then
  printf 'mock chown: operation not permitted (mocked)\n' >&2
  exit 1
fi
last="${!#}"
chmod -R u+w "$last"
EOF

  chmod +x "$bindir/curl" "$bindir/sudo" "$bindir/systemctl" "$bindir/ssh" "$bindir/rsync" "$bindir/chown"
}
