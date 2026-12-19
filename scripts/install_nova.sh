#!/usr/bin/env bash
# Install the Nova streaming client (com.papi_ux.Nova) as a *system* flatpak
# from the official papi-ux/nova GitHub releases. The sha256 checksum
# published next to the bundle is verified BEFORE anything is installed
# (like the official Nova guide). Idempotent: skipped when Nova is already
# installed, unless --force is given.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/../lib/common.sh"
# shellcheck source=lib/nova.sh
source "$SCRIPT_DIR/../lib/nova.sh"

usage() {
  cat <<'EOF'
Usage: install_nova.sh [options]

Download the Nova Linux flatpak bundle (Nova-Linux-x86_64-alpha.flatpak)
from the papi-ux/nova GitHub releases, verify its sha256 checksum and
install it as a system flatpak (sudo required). When the org.kde.Platform//6.10
runtime is missing, flatpak fetches it from flathub automatically (the
flathub remote must be configured).

Options:
  -f, --force    reinstall even if Nova is already installed
  -h, --help     show this help

Environment:
  NOVA_VERSION   pin an exact release tag (with or without the leading "v",
                 e.g. 1.5.0.1); default: latest stable via the GitHub API
  DRY_RUN=1      print what would be done without writing anything
  GITHUB_TOKEN   optional token to raise the GitHub API rate limit (passed to
                 curl via stdin, never in the process arguments)

Exit status:
  0   installed, already installed (skip), or dry-run
  2   skipped: sudo unavailable (no root, no terminal to prompt)
  1   any failure (download, sha256 mismatch, flatpak error)
EOF
}

# resolve_nova_release: print "<tag> <bundle-url> <sha256-url>" (space
# separated: URLs never contain spaces). With NOVA_VERSION set, the download
# URLs are built directly (no API call); otherwise the latest stable release
# is queried and the asset URLs are taken from the API response. Uses jq when
# available, with a grep-based fallback (set STEAMOS_KIT_NO_JQ=1 to force it).
# Dies when the release cannot be resolved or publishes no checksum asset:
# installing without a verified checksum is refused.
resolve_nova_release() {
  if [ -n "${NOVA_VERSION:-}" ]; then
    local tag=${NOVA_VERSION#v}
    printf 'v%s %s %s\n' "$tag" \
      "https://github.com/$NOVA_REPO/releases/download/v$tag/$NOVA_ASSET" \
      "https://github.com/$NOVA_REPO/releases/download/v$tag/$NOVA_ASSET.sha256"
    return 0
  fi
  local api_url="https://api.github.com/repos/$NOVA_REPO/releases/latest"
  local json
  json=$(github_api "$api_url") \
    || die "cannot query $api_url (repository not found, or GitHub API rate-limited)"
  local tag="" bundle_url="" sha_url=""
  if command -v jq >/dev/null 2>&1 && [ "${STEAMOS_KIT_NO_JQ:-0}" != "1" ]; then
    tag=$(printf '%s' "$json" | jq -r '.tag_name // empty' 2>/dev/null || true)
    bundle_url=$(printf '%s' "$json" | jq -r --arg n "$NOVA_ASSET" \
      '.assets[]? | select(.name? == $n) | .browser_download_url // empty' 2>/dev/null | head -n 1 || true)
    sha_url=$(printf '%s' "$json" | jq -r --arg n "$NOVA_ASSET.sha256" \
      '.assets[]? | select(.name? == $n) | .browser_download_url // empty' 2>/dev/null | head -n 1 || true)
  fi
  if [ -z "$tag" ] || [ -z "$bundle_url" ] || [ -z "$sha_url" ]; then
    # Fallback without jq (or when jq failed): same extraction, applied
    # best-effort to the raw JSON.
    local urls
    tag=$(grep -m1 '"tag_name"' <<< "$json" | sed -E 's/.*"tag_name" *: *"([^"]*)".*/\1/' || true)
    urls=$(printf '%s' "$json" | grep '"browser_download_url"' | grep -oE 'https://[^"]+' || true)
    sha_url=$(printf '%s\n' "$urls" | grep -F -- "$NOVA_ASSET.sha256" | head -n 1 || true)
    bundle_url=$(printf '%s\n' "$urls" | grep -F -- "$NOVA_ASSET" | grep -vF -- '.sha256' | head -n 1 || true)
  fi
  [ -n "$tag" ] || die "no tag_name found in the latest release of $NOVA_REPO"
  [ -n "$bundle_url" ] || die "no $NOVA_ASSET asset found in the latest release of $NOVA_REPO"
  [ -n "$sha_url" ] || die "no $NOVA_ASSET.sha256 asset found in the latest release of $NOVA_REPO (refusing to install without a checksum)"
  printf '%s %s %s\n' "$tag" "$bundle_url" "$sha_url"
}

main() {
  local force=0
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -f|--force) force=1 ;;
      -h|--help)  usage; return 0 ;;
      *)          die "unknown argument: $1 (see --help)" ;;
    esac
    shift
  done

  # Dry-run first: it must never fail on the environment (no flatpak, Nova
  # already installed) and never write anything — same contract as
  # register_nova_shortcut.sh.
  if [ "$DRY_RUN" = "1" ]; then
    printf '[dry-run] would install Nova (%s) as a system flatpak from the %s releases\n' "$NOVA_APP_ID" "$NOVA_REPO" >&2
    return 0
  fi

  require_cmd flatpak

  local already=0
  if nova_installed; then
    already=1
    if [ "$force" != "1" ]; then
      log "Nova ($NOVA_APP_ID) is already installed — skipping (use --force to reinstall)"
      return 0
    fi
  fi

  require_cmd curl
  require_cmd sha256sum

  # The install is a *system* flatpak install: root is required. Mirror the
  # Decky installer behavior: passwordless sudo, an interactive prompt when a
  # terminal is available, otherwise skip with the manual command.
  # Exit code 2 signals the skip to callers (install.sh) so they can show the
  # sudo-oriented warning instead of the Steam-closed one.
  local -a as_root=(sudo)
  if sudo -n true 2>/dev/null; then
    as_root=(sudo -n)
  elif [ -t 0 ]; then
    warn "sudo requires a password; the flatpak install will prompt for it"
  else
    warn "installing Nova as a system flatpak needs root, but passwordless sudo is"
    warn "unavailable and there is no terminal to prompt for a password. Skipping the Nova installation."
    warn "to install Nova: run ./scripts/install_nova.sh directly on the machine, or configure"
    warn "NOPASSWD sudo, then re-run ./install.sh (it is idempotent)."
    return 2
  fi

  local release tag bundle_url sha_url
  release=$(resolve_nova_release) || return 1
  read -r tag bundle_url sha_url <<< "$release"
  log "Nova release: $tag"

  local tmp
  tmp=$(mktemp -d) || die "mktemp failed"
  # The trap expands the path now on purpose: tmp is local to main and would
  # be unset by the time the EXIT trap fires.
  # shellcheck disable=SC2064
  trap "rm -rf '$tmp'" EXIT

  log "downloading $bundle_url"
  if ! curl -fsSL "$bundle_url" -o "$tmp/$NOVA_ASSET"; then
    die "failed to download $bundle_url"
  fi
  log "downloading $sha_url"
  if ! curl -fsSL "$sha_url" -o "$tmp/$NOVA_ASSET.sha256"; then
    die "failed to download $sha_url (refusing to install without a checksum)"
  fi

  # Verify the checksum BEFORE installing, like the official Nova guide.
  log "verifying the sha256 checksum"
  if ! (cd "$tmp" && sha256sum -c "$NOVA_ASSET.sha256"); then
    die "sha256 mismatch for $NOVA_ASSET — refusing to install (corrupted download or re-published release); re-run the script, or verify the checksum on the release page"
  fi

  # Runtime: flatpak fetches org.kde.Platform//6.10 from flathub automatically
  # when the remote is configured; without flathub the install cannot work.
  if ! nova_runtime_installed; then
    if flathub_remote_present; then
      log "runtime $NOVA_RUNTIME not installed — flatpak will fetch it from flathub"
    else
      die "runtime $NOVA_RUNTIME is not installed and no flathub remote is configured — add it first with: sudo flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo"
    fi
  fi

  local -a install_args=(install --system -y --noninteractive)
  if [ "$already" = "1" ]; then
    # --force on an existing install: --reinstall replaces it even when the
    # version is identical.
    install_args+=(--reinstall)
  fi
  install_args+=("$tmp/$NOVA_ASSET")
  log "installing Nova as a system flatpak (sudo)"
  if ! run "${as_root[@]}" flatpak "${install_args[@]}"; then
    die "the flatpak install of Nova failed (see its output above)"
  fi
  if ! nova_installed; then
    die "the flatpak install finished but $NOVA_APP_ID is not installed"
  fi
  log "Nova $tag installed (system flatpak: $NOVA_APP_ID)"
  info "next step: register the Steam shortcut with Steam closed: scripts/register_nova_shortcut.sh"
}

main "$@"
