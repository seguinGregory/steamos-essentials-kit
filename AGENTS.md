# AGENTS.md

Instructions for AI coding agents working on this repository. The
contributor-facing guide is [CONTRIBUTING.md](CONTRIBUTING.md); this file adds
the agent-relevant operational knowledge.

## Project

Idempotent bash installer kit for SteamOS 3.x machines (HTPC / console-style
PC): Decky Loader + plugins, optional Nova/Moonlight streaming clients. Runs
locally or over SSH (`--target USER@HOST`).

- `install.sh`, `uninstall.sh` — entry points.
- `lib/` — shared helpers: `common.sh` (logging, file install, plugin list
  parsing), `decky.sh`, `nova.sh`, `moonlight.sh`.
- `scripts/` — step scripts: `install_plugin.sh`, `install_nova.sh`,
  `register_nova_shortcut.sh`, `install_moonlight.sh`, `check.sh`.
- `config/plugins.list` — plugins to install, format
  `<owner/repo>|<on|off>|<description>` (`#` = comment, 3 pipe-separated
  fields).
- `tests/` — bats suite, fully mocked (see `tests/test_helper.bash`).

## Commands

```bash
bats tests/            # bats 1.13, fully mocked: no network, no root
shellcheck -x -P . install.sh uninstall.sh lib/*.sh scripts/*.sh   # 0.12
```

CI runs exactly these on every PR (pinned versions, shellcheck
checksum-verified). Pushing a tag `v*` builds the release tarball
(`.github/workflows/release.yml`).

## Conventions

- Conventional Commits; a scope is welcome (e.g. `feat(nova): …`).
  Imperative subject of 72 characters at most, no `Co-authored-by` trailer,
  no agent session traces (links, "Generated with" mentions, session IDs).
- Comments, docstrings and documentation in English.
- Shell: `set -euo pipefail`, idempotent, loud on failure, `--dry-run`
  wherever a script writes something.
- One commit per feature: implementation + tests + docs together. Stay in
  scope; wider refactors go in dedicated commits.

## Gotchas (hard-won — do not rediscover)

- The official Decky installer re-execs itself via `sudo "$0"`: the
  downloaded file must be `chmod 700` before execution.
- The Decky installer leaves `~/homebrew/plugins` root-owned: the kit
  auto-chowns it (`decky_ensure_plugins_writable`).
- `steamos-manager` relaunches Steam in Gaming Mode: Nova shortcut
  registration requires Desktop Mode first. Over SSH, the code assumes
  `DISPLAY=:0` and the per-user runtime dir `/run/user/$(id -u)` (i.e.
  `/run/user/1000` for the `deck` user; override `STEAMOS_KIT_XDG_RUNTIME_DIR`)
  — reuse that pattern, do not hardcode `1000`.
- Never edit `shortcuts.vdf` directly: binary, owned by Steam/Nova. Use
  Nova's official `--register-steam-shortcut` mechanism.
- Stock SteamOS needs `sudo steamos-readonly disable` before installing
  Decky (lost on reboot).
- `install.sh` reads `config/plugins.list` relative to its own location;
  `check.sh` honors the `STEAMOS_KIT_PLUGINS_LIST` override.
- Tests must never touch the real system or the network: extend the mocks
  in `tests/test_helper.bash` rather than working around them.
