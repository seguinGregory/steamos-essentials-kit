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
#   MOCK_STEAM_RUNNING=1         mock pgrep reports Steam as running
#   MOCK_PGREP_MATCH=NAME        mock pgrep only matches args containing NAME
#                                (simulates one specific Steam process, e.g. reaper)
#   MOCK_FLATPAK_INSTALL_FAIL=1  mock flatpak install fails
#   MOCK_FLATPAK_INSTALL_NO_MARK=1  mock flatpak install exits 0 without marking
#                                the app installed (post-install check branch)
#   MOCK_FLATPAK_RUN_FAIL=1      mock flatpak run fails
#   MOCK_FLATPAK_UNINSTALL_FAIL=1  mock flatpak uninstall fails
#   MOCK_FLATPAK_NO_RUNTIME=1    mock flatpak install does not pull the KDE runtime
#   MOCK_FLATPAK_REMOTES=...     mock flatpak remotes list (default: flathub)
#   MOCK_FLATPAK_REGISTER_NOWRITE=1  mock register-steam-shortcut exits 0 without
#                                writing the shortcut
#   MOCK_NOVA_SHA256=...         custom content served for the Nova .sha256 asset
#
# setup_kit_env also isolates the Nova/Steam surface: STEAM_USERDATA_DIR points
# into the temporary HOME, STEAMOS_KIT_XDG_RUNTIME_DIR at an existing temporary
# directory (so the graphical-session detection is deterministic) and DISPLAY /
# XDG_RUNTIME_DIR are unset (no inherited session leaks into the tests).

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
  export STEAM_USERDATA_DIR="$HOME/.local/share/Steam/userdata"
  export STEAMOS_KIT_XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/xdg-runtime"
  mkdir -p "$STEAMOS_KIT_XDG_RUNTIME_DIR"
  # No inherited graphical session: the tests control DISPLAY themselves.
  unset DISPLAY XDG_RUNTIME_DIR
  export MOCK_FLATPAK_STATE="$BATS_TEST_TMPDIR/flatpak-state"
  mkdir -p "$MOCK_FLATPAK_STATE/installed"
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
      papi-ux/nova)
        # Latest stable Nova release with the flatpak bundle + its sha256.
        printf '%s\n' '{"tag_name":"v1.5.0.1","assets":[{"name":"Nova-Linux-x86_64-alpha.flatpak","browser_download_url":"https://mock.local/Nova-Linux-x86_64-alpha.flatpak"},{"name":"Nova-Linux-x86_64-alpha.flatpak.sha256","browser_download_url":"https://mock.local/Nova-Linux-x86_64-alpha.flatpak.sha256"}]}'
        exit 0
        ;;
      papi-ux/nova-no-sha)
        # Nova release WITHOUT the .sha256 asset: the install must be refused.
        printf '%s\n' '{"tag_name":"v1.5.0.1","assets":[{"name":"Nova-Linux-x86_64-alpha.flatpak","browser_download_url":"https://mock.local/Nova-Linux-x86_64-alpha.flatpak"}]}'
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
  # Nova assets. The .sha256 patterns must come first: the bundle URL is a
  # substring of the checksum URL. The pinned-version URLs (github.com
  # releases/download) serve the same fixtures.
  *Nova-Linux-x86_64-alpha.flatpak.sha256)
    if [ -n "${MOCK_NOVA_SHA256:-}" ]; then
      if [ -n "$out" ]; then
        printf '%s\n' "$MOCK_NOVA_SHA256" > "$out"
      else
        printf '%s\n' "$MOCK_NOVA_SHA256"
      fi
      exit 0
    fi
    src="$MOCK_FIXTURES/Nova-Linux-x86_64-alpha.flatpak.sha256"
    ;;
  *Nova-Linux-x86_64-alpha.flatpak)
    src="$MOCK_FIXTURES/Nova-Linux-x86_64-alpha.flatpak"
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

  # Mock flatpak: state lives in $MOCK_FLATPAK_STATE/installed as one marker
  # file per ref (slashes replaced by underscores). The mock knows the Nova
  # app id + KDE runtime (local bundle installs) and the Moonlight app id
  # (remote installs from flathub); every call is logged.
  cat > "$bindir/flatpak" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'flatpak %s\n' "$*" >> "$MOCK_CALLS_LOG"
state=${MOCK_FLATPAK_STATE:?}/installed
marker() { printf '%s/%s\n' "$state" "${1//\//_}"; }
cmd=${1:-}
if [ "$#" -gt 0 ]; then
  shift
fi
case "$cmd" in
  info)
    [ "$#" -gt 0 ] || exit 1
    ref="${!#}"
    [ -f "$(marker "$ref")" ]
    ;;
  remotes)
    printf '%s\n' "${MOCK_FLATPAK_REMOTES-flathub}"
    ;;
  install)
    if [ "${MOCK_FLATPAK_INSTALL_FAIL:-0}" = "1" ]; then
      printf 'mock flatpak: install failed (mocked)\n' >&2
      exit 1
    fi
    [ "$#" -gt 0 ] || exit 1
    ref="${!#}"
    case "$ref" in
      *.flatpak)
        # Local bundle install (Nova): the bundle file must exist, a real
        # flatpak would fail the same way otherwise.
        if [ ! -f "$ref" ]; then
          printf 'mock flatpak: bundle not found: %s\n' "$ref" >&2
          exit 1
        fi
        if [ "${MOCK_FLATPAK_INSTALL_NO_MARK:-0}" != "1" ]; then
          touch "$(marker 'com.papi_ux.Nova')"
          if [ "${MOCK_FLATPAK_NO_RUNTIME:-0}" != "1" ]; then
            touch "$(marker 'org.kde.Platform//6.10')"
          fi
        fi
        ;;
      com.moonlight_stream.Moonlight)
        # Remote install (Moonlight from flathub): the last argument is the
        # app ref, no bundle file involved.
        if [ "${MOCK_FLATPAK_INSTALL_NO_MARK:-0}" != "1" ]; then
          touch "$(marker "$ref")"
        fi
        ;;
      *)
        printf 'mock flatpak: cannot install %s (not a bundle file, unknown remote ref)\n' "$ref" >&2
        exit 1
        ;;
    esac
    ;;
  run)
    if [ "${MOCK_FLATPAK_RUN_FAIL:-0}" = "1" ]; then
      printf 'mock flatpak: run failed (mocked)\n' >&2
      exit 1
    fi
    case " $* " in
      *" --register-steam-shortcut "*)
        if [ "${MOCK_FLATPAK_REGISTER_NOWRITE:-0}" != "1" ]; then
          # Nova edits the existing shortcuts.vdf when there is one,
          # otherwise it creates one for the current user.
          target=""
          for f in "$STEAM_USERDATA_DIR"/*/config/shortcuts.vdf; do
            if [ -f "$f" ]; then
              target=$f
              break
            fi
          done
          if [ -z "$target" ]; then
            mkdir -p "$STEAM_USERDATA_DIR/mockuser/config"
            target="$STEAM_USERDATA_DIR/mockuser/config/shortcuts.vdf"
          fi
          printf 'AppName\nNova\nExe\nflatpak run com.papi_ux.Nova --standalone\n' >> "$target"
        fi
        ;;
    esac
    ;;
  uninstall)
    if [ "${MOCK_FLATPAK_UNINSTALL_FAIL:-0}" = "1" ]; then
      printf 'mock flatpak: uninstall failed (mocked)\n' >&2
      exit 1
    fi
    [ "$#" -gt 0 ] || exit 1
    ref="${!#}"
    rm -f "$(marker "$ref")"
    ;;
  *)
    printf 'mock flatpak: unsupported command %s\n' "$cmd" >&2
    exit 1
    ;;
esac
EOF

  # Mock pgrep: reports Steam as running when MOCK_STEAM_RUNNING=1, or only
  # for the process named in MOCK_PGREP_MATCH (e.g. reaper).
  cat > "$bindir/pgrep" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'pgrep %s\n' "$*" >> "$MOCK_CALLS_LOG"
if [ "${MOCK_STEAM_RUNNING:-0}" = "1" ]; then
  printf '4242\n'
  exit 0
fi
if [ -n "${MOCK_PGREP_MATCH:-}" ]; then
  case " $* " in
    *" $MOCK_PGREP_MATCH "*)
      printf '4242\n'
      exit 0
      ;;
  esac
fi
exit 1
EOF

  chmod +x "$bindir/curl" "$bindir/sudo" "$bindir/systemctl" "$bindir/ssh" "$bindir/rsync" "$bindir/chown" "$bindir/flatpak" "$bindir/pgrep"
}
