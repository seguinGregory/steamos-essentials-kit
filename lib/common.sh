#!/usr/bin/env bash
# Common helpers shared by every script of the kit: logging, a dry-run aware
# command runner, confirmation prompt, preflight checks, idempotent file
# installation, plugins.list parsing, GitHub API queries and remote
# (--target) deployment.
#
# This file is meant to be sourced, not executed.

# shellcheck shell=bash

: "${DRY_RUN:=0}"
: "${ASSUME_YES:=0}"

log()  { printf '==> %s\n' "$*"; }
info() { printf '%s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
ok()   { printf 'OK   : %s\n' "$*"; }
ko()   { printf 'KO   : %s\n' "$*" >&2; }

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

# github_api <url>: query the GitHub API. GITHUB_TOKEN is passed to curl via
# stdin (curl -H @-) so the token never appears in the process arguments.
github_api() {
  local url=$1
  if [ -n "${GITHUB_TOKEN:-}" ]; then
    printf 'Authorization: Bearer %s\n' "$GITHUB_TOKEN" | curl -fsSL -H @- "$url"
  else
    curl -fsSL "$url"
  fi
}

# run <cmd> [args...]: execute cmd, or only print it when DRY_RUN=1.
run() {
  if [ "$DRY_RUN" = "1" ]; then
    printf '[dry-run] would execute:' >&2
    printf ' %q' "$@" >&2
    printf '\n' >&2
    return 0
  fi
  "$@"
}

# confirm <message>: ask for confirmation, unless ASSUME_YES=1 or DRY_RUN=1.
confirm() {
  if [ "$ASSUME_YES" = "1" ] || [ "$DRY_RUN" = "1" ]; then
    return 0
  fi
  local reply
  printf '%s [y/N] ' "$1"
  read -r reply || return 1
  case "$reply" in
    y|Y|yes|YES) return 0 ;;
    *)           return 1 ;;
  esac
}

# install_file <src> <dst> [mode]: copy src to dst (default mode 0644) only
# when the content differs, so that re-running the installer is a no-op.
# When the content is identical but the mode differs, the mode is fixed.
install_file() {
  local src=$1 dst=$2 mode=${3:-0644}
  if [ -f "$dst" ] && cmp -s "$src" "$dst"; then
    if [ "$(stat -c '%a' "$dst")" != "${mode#0}" ]; then
      run chmod "$mode" "$dst"
    fi
    log "unchanged: $dst"
    return 0
  fi
  run install -D -m "$mode" "$src" "$dst"
  if [ "$DRY_RUN" != "1" ]; then
    log "installed: $dst"
  fi
}

# opt_dir: print the directory where the kit files are installed. Default is
# /opt/steamos-essentials-kit; when it is not writable without root, fall back
# to ~/.local/share/steamos-essentials-kit (the kit only ever writes inside
# /opt/steamos-essentials-kit and ~). This function performs no writes, so it
# is safe to call in dry-run mode.
opt_dir() {
  if [ -n "${STEAMOS_KIT_OPT_DIR:-}" ]; then
    printf '%s\n' "$STEAMOS_KIT_OPT_DIR"
    return 0
  fi
  local dir=/opt/steamos-essentials-kit
  if { [ -d "$dir" ] && [ -w "$dir" ]; } || { [ ! -e "$dir" ] && [ -w "$(dirname "$dir")" ]; }; then
    printf '%s\n' "$dir"
    return 0
  fi
  local fallback="$HOME/.local/share/steamos-essentials-kit"
  warn "$dir is not writable without root; using $fallback instead."
  warn "to install into /opt, pre-create it: sudo install -d -o \"\$USER\" $dir"
  printf '%s\n' "$fallback"
}

# preflight: check that the machine looks like SteamOS and report the SSH
# prerequisites. Every check is a non-blocking warning: the kit installs its
# own files inside ~ (or a user-writable /opt directory) and does not need
# root for them.
preflight() {
  local os_release=${OS_RELEASE_FILE:-/etc/os-release}
  if [ -r "$os_release" ]; then
    if grep -qiE '^ID="?steamos"?' "$os_release"; then
      log "SteamOS detected ($(grep -E '^PRETTY_NAME=' "$os_release" | head -n 1 | cut -d= -f2- | tr -d '"'))"
    else
      warn "SteamOS not detected in $os_release — this kit targets SteamOS 3.x; continuing anyway"
    fi
  else
    warn "cannot read $os_release — skipping SteamOS detection"
  fi
  if command -v systemctl >/dev/null 2>&1; then
    if systemctl is-active --quiet sshd 2>/dev/null; then
      log "sshd is active"
    else
      warn "sshd does not appear to be active — enable it with: sudo systemctl enable --now sshd"
    fi
  fi
  if command -v sudo >/dev/null 2>&1; then
    if sudo -n true 2>/dev/null; then
      log "passwordless sudo is available"
    else
      warn "sudo -n fails (password required) — the kit files install into ~ without root, but"
      warn "  the official Decky installer re-execs itself via sudo and writes a system systemd"
      warn "  unit, so installing Decky needs an interactive sudo password or NOPASSWD sudo."
    fi
  else
    warn "sudo not found — the Decky Loader installation will be skipped"
  fi
}

# read_plugins <file>: print "repo|state|name" for each active line of a
# plugins.list file (blank lines and #-comments are skipped, whitespace is
# trimmed). "name" is the repository name, used as the plugin directory name.
# Any state other than on/off is reported with a warning and treated as off
# by the callers (only "on" triggers an action).
read_plugins() {
  local file=$1
  [ -r "$file" ] || die "plugins list not found: $file"
  grep -vE '^[[:space:]]*(#|$)' "$file" | while IFS='|' read -r repo state _desc; do
    repo=$(printf '%s' "$repo" | tr -d '[:space:]')
    state=$(printf '%s' "$state" | tr -d '[:space:]')
    if [ -z "$repo" ]; then
      continue
    fi
    case "$state" in
      on|off) ;;
      *) warn "invalid state '$state' for $repo in $file (expected on|off) — treating it as off" ;;
    esac
    printf '%s|%s|%s\n' "$repo" "$state" "${repo#*/}"
  done
}

# run_on_target <user@host> <script> [args...]: rsync the kit to a temporary
# directory on the target, then execute <script> there over ssh. The code runs
# on the target as a whole; no one-off commands are sent piecemeal. The remote
# temporary directory is always cleaned up, including on failure.
run_on_target() {
  local target=$1 script=$2
  shift 2
  if [ "$DRY_RUN" = "1" ]; then
    printf '[dry-run] would rsync the kit to %s and run there:' "$target" >&2
    printf ' %q' "$script" "$@" >&2
    printf '\n' >&2
    return 0
  fi
  require_cmd ssh
  require_cmd rsync
  local repo_dir
  repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
  local remote_dir
  log "deploying the kit to $target"
  if ! remote_dir=$(ssh "$target" 'mktemp -d /tmp/steamos-essentials-kit.XXXXXX'); then
    die "ssh to $target failed (check that sshd is running and your SSH keys are set up)"
  fi
  # Validate the probe output before using it: a motd/banner mixed into
  # stdout must never end up in a remote path we later rm -rf. mktemp
  # replaces the XXXXXX template with exactly 6 alphanumeric characters.
  case "$remote_dir" in
    /tmp/steamos-essentials-kit.[A-Za-z0-9][A-Za-z0-9][A-Za-z0-9][A-Za-z0-9][A-Za-z0-9][A-Za-z0-9]) ;;
    *)
      die "unexpected mktemp output from $target: $(printf '%q' "$remote_dir") (refusing to continue)"
      ;;
  esac
  if ! rsync -az --delete --exclude='.git' -e ssh "$repo_dir/" "$target:$remote_dir/"; then
    # Clean up the remote directory before dying: no leak on failure.
    # shellcheck disable=SC2029 # client-side expansion is intentional (validated path)
    ssh "$target" "rm -rf '$remote_dir'" || warn "could not remove $remote_dir on $target"
    die "rsync to $target:$remote_dir failed"
  fi
  local quoted_args=""
  if [ "$#" -gt 0 ]; then
    quoted_args=$(printf '%q ' "$@")
  fi
  log "running $script on $target"
  local rc=0
  # The remote command is intentionally built client-side: the directory and
  # the script name come from the kit itself, and the arguments are %q-escaped.
  # shellcheck disable=SC2029
  ssh "$target" "cd '$remote_dir' && bash './$script' $quoted_args" || rc=$?
  # shellcheck disable=SC2029 # client-side expansion is intentional (see above)
  ssh "$target" "rm -rf '$remote_dir'" || warn "could not remove $remote_dir on $target"
  return "$rc"
}

# remote_present: true when the given flatpak remote (default: flathub) is
# configured on the system flatpak installation. Used before installing a
# flatpak from a remote (Moonlight, parameterized) or when a bundle runtime
# must be fetched from flathub (Nova, hardcoded there). The output is captured
# first (explicit guard + here-string), so a failing `flatpak remotes` reads
# as "remote absent", not as a pipefail surprise.
remote_present() {
  local remote=${1:-flathub}
  command -v flatpak >/dev/null 2>&1 || return 1
  local remotes
  remotes=$(flatpak remotes --system --columns=name 2>/dev/null) || return 1
  grep -qx "$remote" <<< "$remotes"
}

# flathub_remote_present: flathub special case, kept for Nova (its runtime is
# fetched from flathub, hardcoded legitimately).
flathub_remote_present() {
  remote_present flathub
}
