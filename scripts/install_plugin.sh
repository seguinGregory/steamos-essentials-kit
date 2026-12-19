#!/usr/bin/env bash
# Install a Decky plugin from the latest GitHub release zip into
# ~/homebrew/plugins/<name>. Idempotent: a plugin with its plugin.json in
# place is skipped unless --force is given; a partial directory (interrupted
# install) is replaced cleanly. The new files are staged in a temporary
# directory under $PLUGINS_DIR and moved into place atomically.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/../lib/common.sh"
# shellcheck source=lib/decky.sh
source "$SCRIPT_DIR/../lib/decky.sh"

usage() {
  cat <<'EOF'
Usage: install_plugin.sh [options] <owner/repo>

Download the latest release zip of a GitHub repository and install it as a
Decky plugin into ~/homebrew/plugins/<repo-name>.

When a release publishes several zip assets, the one whose name contains the
repository name (case-insensitive) is preferred; otherwise the first zip
asset is used.

Options:
  -f, --force    reinstall even if the plugin is already present
  -h, --help     show this help

Environment:
  DRY_RUN=1      print what would be done without writing anything
  GITHUB_TOKEN   optional token to raise the GitHub API rate limit (passed to
                 curl via stdin, never in the process arguments)
EOF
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

# fetch_latest_zip_url <owner/repo>: print the browser_download_url of the
# latest release zip. Among several zip assets, the one whose name contains
# the repository name (case-insensitive) is preferred; otherwise the first
# zip asset is used (documented fallback). Uses jq when available, with a
# grep-based fallback (set STEAMOS_KIT_NO_JQ=1 to force it). Dies when the
# repository cannot be queried or publishes no zip asset.
fetch_latest_zip_url() {
  local repo=$1
  local name=${repo#*/}
  local lower_name
  lower_name=$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')
  local api_url="https://api.github.com/repos/$repo/releases/latest"
  local json
  json=$(github_api "$api_url") \
    || die "cannot query $api_url (repository not found, or GitHub API rate-limited)"
  local zip_url=""
  if command -v jq >/dev/null 2>&1 && [ "${STEAMOS_KIT_NO_JQ:-0}" != "1" ]; then
    zip_url=$(printf '%s' "$json" | jq -r --arg name "$lower_name" '
      [.assets[]? | select(.name? | test("\\.zip$"; "i"))] as $zips
      | ($zips | map(select(.name | ascii_downcase | contains($name)))) as $pref
      | (if ($pref | length) > 0 then $pref[0] else $zips[0] end).browser_download_url // empty
    ' 2>/dev/null || true)
  fi
  if [ -z "$zip_url" ]; then
    # Fallback without jq (or when jq failed): same preference, applied
    # best-effort to the download URLs.
    local urls
    urls=$(printf '%s' "$json" | grep '"browser_download_url"' | grep -oiE 'https://[^"]+\.zip' | tr -d '"' || true)
    zip_url=$(printf '%s\n' "$urls" | grep -iF -- "$name" | head -n 1 || true)
    if [ -z "$zip_url" ]; then
      zip_url=$(printf '%s\n' "$urls" | head -n 1)
    fi
  fi
  [ -n "$zip_url" ] || die "no .zip asset found in the latest release of $repo"
  printf '%s\n' "$zip_url"
}

# extract_zip <archive> <dest>: extract a zip with whatever tool is available
# (SteamOS ships bsdtar via libarchive; unzip as a fallback). bsdtar refuses
# paths escaping the target directory (../) by default.
extract_zip() {
  local archive=$1 dest=$2
  mkdir -p "$dest"
  if command -v bsdtar >/dev/null 2>&1; then
    bsdtar -xf "$archive" -C "$dest"
  elif command -v unzip >/dev/null 2>&1; then
    unzip -q "$archive" -d "$dest"
  else
    die "neither bsdtar nor unzip is available to extract $archive"
  fi
}

# plugin_root <dir>: print the directory that contains plugin.json (the root
# of an extracted Decky plugin), searching the top level and one level deep.
plugin_root() {
  local dir=$1 sub
  if [ -f "$dir/plugin.json" ]; then
    printf '%s\n' "$dir"
    return 0
  fi
  for sub in "$dir"/*/; do
    if [ -f "${sub}plugin.json" ]; then
      printf '%s\n' "${sub%/}"
      return 0
    fi
  done
  return 1
}

main() {
  local force=0 repo=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -f|--force) force=1 ;;
      -h|--help)  usage; return 0 ;;
      -*)         die "unknown option: $1 (see --help)" ;;
      *)          repo=$1 ;;
    esac
    shift
  done
  if [ -z "$repo" ]; then
    usage >&2
    die "missing <owner/repo> argument"
  fi
  case "$repo" in
    */*) ;;
    *)   die "expected <owner/repo>, got: $repo" ;;
  esac

  local name=${repo#*/}
  local dest="$PLUGINS_DIR/$name"

  # A plugin counts as installed only when its plugin.json is in place: a
  # partial directory (interrupted install) is reinstalled cleanly below.
  if [ "$force" != "1" ] && [ -f "$dest/plugin.json" ]; then
    log "plugin $name already installed in $dest — skipping (use --force to reinstall)"
    return 0
  fi

  if [ "$DRY_RUN" = "1" ]; then
    printf '[dry-run] would install plugin %s into %s\n' "$repo" "$dest" >&2
    return 0
  fi

  require_cmd curl
  log "fetching the latest release of $repo"
  local zip_url
  zip_url=$(fetch_latest_zip_url "$repo")
  log "downloading $zip_url"

  local tmp stage
  tmp=$(mktemp -d) || die "mktemp failed"
  # The trap expands the paths now on purpose: tmp/stage are local to main
  # and would be unset by the time the EXIT trap fires.
  # shellcheck disable=SC2064
  trap "rm -rf '$tmp'" EXIT

  if ! curl -fsSL "$zip_url" -o "$tmp/plugin.zip"; then
    die "failed to download $zip_url"
  fi
  extract_zip "$tmp/plugin.zip" "$tmp/extracted" \
    || die "could not extract the release zip of $repo"

  local root
  root=$(plugin_root "$tmp/extracted") \
    || die "no plugin.json found in the release zip of $repo (not a Decky plugin?)"

  # Stage the new files under $PLUGINS_DIR (same filesystem as the target)
  # so the final move is atomic: an interrupted install never leaves a
  # half-copied plugin behind.
  mkdir -p "$PLUGINS_DIR"
  if ! stage=$(mktemp -d "$PLUGINS_DIR/.staging.XXXXXX"); then
    die "cannot create a staging directory in $PLUGINS_DIR"
  fi
  # shellcheck disable=SC2064 # expand now: locals are unset when EXIT fires
  trap "rm -rf '$tmp' '$stage'" EXIT

  cp -R "$root"/. "$stage"/

  if [ -e "$dest" ]; then
    # Reinstall (--force or partial directory): move the old install aside,
    # swap the staged plugin in, and roll back if the swap fails.
    local old
    old=$(mktemp -d "$PLUGINS_DIR/.old.XXXXXX") || die "cannot create a backup directory in $PLUGINS_DIR"
    rmdir "$old"
    mv "$dest" "$old"
    if mv "$stage" "$dest"; then
      rm -rf "$old"
    else
      mv "$old" "$dest"
      die "failed to install the plugin into $dest (previous install restored)"
    fi
  else
    mv "$stage" "$dest" || die "failed to move the staged plugin into $dest"
  fi
  log "plugin $name installed into $dest"
}

main "$@"
