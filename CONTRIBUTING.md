# Contributing

Thanks for considering a contribution. This file covers the essentials.

## Ways to contribute

- **Bug reports**: open an issue with your SteamOS version and the output of
  `scripts/check.sh` (run on the machine, or `./install.sh --dry-run` output if
  the install itself fails).
- **Pull requests**: fork the repo, create a branch, open a PR against `main`.
  External contributors always work from a fork — that is GitHub's default,
  there is nothing to set up on your side. CI runs on every PR; a green CI is
  expected before merge.

## Development setup — no Steam Machine required

The test suite is **fully mocked** (curl, sudo, systemctl, ssh, rsync, flatpak,
pgrep): every test runs locally, with zero network and zero root. You can
develop and validate changes on any Linux laptop.

Requirements: `bash`, [bats](https://github.com/bats-core/bats-core) 1.13,
[shellcheck](https://github.com/koalaman/shellcheck) 0.12 (same pinned
versions as CI).

```bash
bats tests/            # full suite, mocked, no network
shellcheck -x -P . install.sh uninstall.sh lib/*.sh scripts/*.sh
```

CI runs exactly these two commands on every pull request.

## Conventions

- **Commits**: Conventional Commits; a scope is welcome (e.g.
  `feat(nova): …`). Imperative subject of 72 characters at most, no
  `Co-authored-by` trailer. One commit per feature, implementation + tests
  + docs together.
- **Language**: comments, docstrings and documentation in English.
- **Scope**: keep changes focused; a wider refactor goes in a dedicated
  commit or PR, called out in the description.
- **Shell code**: idempotent, loud on failure, `--dry-run` support wherever a
  script writes something.

## Good to know

- `install.sh --dry-run` prints what would be done without writing anything.
- The mocks and their environment knobs are documented in
  [`tests/test_helper.bash`](tests/test_helper.bash) — read it before writing a
  test.

Environment overrides for advanced use and tests: `STEAMOS_KIT_OPT_DIR`,
`HOMEBREW_DIR`, `DECKY_INSTALLER_URL`, `NOVA_VERSION`,
`NOVA_REPO`/`NOVA_ASSET`/`NOVA_APP_ID`/`NOVA_RUNTIME`,
`MOONLIGHT_APP_ID`/`MOONLIGHT_REMOTE`, `STEAM_USERDATA_DIR`,
`STEAMOS_KIT_XDG_RUNTIME_DIR`, `DRY_RUN=1`/`ASSUME_YES=1`.
