# steamos-essentials-kit

Idempotent installer for a custom **Steam Machine running SteamOS 3.x** (HTPC /
console-style PC): [Decky Loader](https://github.com/SteamDeckHomebrew/decky-loader)
+ plugins, and optionally the [Nova](https://github.com/papi-ux/nova) streaming
client with a Steam shortcut launchable from the controller. Runs locally or over
SSH, safe to re-run.

> **This kit does not install SteamOS** — it assumes SteamOS 3.x is already
> installed on the machine. See
> [Installing SteamOS itself](#installing-steamos-itself-out-of-scope) if it isn't.

## Installing SteamOS itself (out of scope)

Installing the OS is a separate, one-time step — this kit only configures a
machine that already runs SteamOS 3.x:

- **Official image** — [Valve's SteamOS installation & recovery page](https://store.steampowered.com/steamos/download):
  flash the recovery image to a USB stick (Rufus/Etcher), boot it, follow the
  installer.
- **Community installers**, for example (third-party tools built on Valve's
  image):
  - [28allday/steamos-nvidia-installer](https://github.com/28allday/steamos-nvidia-installer):
    one-click USB installer for PCs with an **NVIDIA RTX** GPU.
  - [louij2/steamos_custom_install](https://github.com/louij2/steamos_custom_install):
    any PC; adds support for **SATA / non-NVMe** and external drives
    (disk picker, partition-naming fixes, `--dry-run` mode).

Once SteamOS is installed, come back here — the kit runs on the machine itself
or over SSH, your choice.

## Get the kit

Download the latest release archive (no git required), verify it, extract:

```bash
curl -LO https://github.com/seguinGregory/steamos-essentials-kit/releases/latest/download/steamos-essentials-kit.tar.gz
curl -LO https://github.com/seguinGregory/steamos-essentials-kit/releases/latest/download/steamos-essentials-kit.tar.gz.sha256
sha256sum -c steamos-essentials-kit.tar.gz.sha256   # optional but recommended
tar xzf steamos-essentials-kit.tar.gz
cd steamos-essentials-kit
```

Every tagged release (`v*`) builds this archive automatically
([workflow](.github/workflows/release.yml)); it contains the kit only (no
tests, no CI). Alternative for developers:

```bash
git clone https://github.com/seguinGregory/steamos-essentials-kit.git
cd steamos-essentials-kit
```

## First time on a Steam Machine?

New to SteamOS? Do this once, on the machine itself, before installing
anything. SSH lets you run the installer from your PC instead of typing
everything on the machine — steps 4 and 5 are only needed for that.

1. **Switch to Desktop Mode**: Steam menu → Power → **Switch to Desktop**.
   Gaming Mode has no terminal.
2. **Open a terminal**: application launcher (bottom-left) → search
   **Konsole**.
3. **Set a password** for the `deck` user if you never did: `passwd`
   (sudo asks for it).
4. **Enable SSH**: `sudo systemctl enable --now sshd`.
5. **Find the machine's IP**: `hostname -I` — it becomes `deck@<ip>` for
   `--target`. Test the connection from your PC: `ssh deck@<ip>` (pick the
   LAN IPv4 if `hostname -I` lists several).
6. **Allow system writes** (Decky only): `sudo steamos-readonly disable`.
   Resets on reboot — if Decky breaks after a SteamOS update, re-run it,
   then re-run `./install.sh` (see Limitations).

For unattended `--target` runs, see Requirements (passwordless sudo).

## What it does

1. **Preflight** — detects SteamOS (`/etc/os-release`), warns about `sshd` and
   passwordless `sudo` (non-blocking).
2. Installs the kit files into `/opt/steamos-essentials-kit` (falls back to
   `~/.local/share/steamos-essentials-kit` when `/opt` is not writable).
3. Installs **Decky Loader** with the
   [official installer](https://github.com/SteamDeckHomebrew/decky-installer).
4. Installs the plugins marked `on` in [config/plugins.list](config/plugins.list)
   (latest GitHub release zip → `~/homebrew/plugins/<name>`), then restarts
   `plugin_loader` **only if something changed**.
5. **Optionally** installs streaming clients (opt-in): **Nova** (`--nova`):
   system flatpak from the `papi-ux/nova` GitHub releases, **sha256 verified
   before install**, plus its **Steam shortcut** registered through Nova's own
   mechanism (launchable with the controller in Gaming Mode); **Moonlight**
   (`--moonlight`): system flatpak from flathub.
6. `scripts/check.sh` verifies the installation (exit 0 = all good).

Everything is **idempotent**: re-running changes nothing.

## Requirements

- **SteamOS 3.x**, x86_64 (Nova ships an x86_64 bundle only).
- For remote installs: `sshd` enabled on the target
  (`sudo systemctl enable --now sshd`), plus `ssh` and `rsync` on your PC.
- **sudo**: the official Decky installer and the Nova flatpak need root. For
  unattended / `--target` runs, configure passwordless sudo (e.g.
  `deck ALL=(ALL) NOPASSWD:ALL` in `/etc/sudoers.d/`) — otherwise those steps are
  skipped with a warning and can be re-run later.
- **Read-only rootfs**: on stock SteamOS, run `sudo steamos-readonly disable`
  before installing Decky (its installer writes a systemd unit in `/etc`). The kit
  files and plugins live in `~` and don't need it.
- **Nova**: the `flathub` remote configured (for the `org.kde.Platform//6.10`
  runtime), and Steam **closed** when registering the shortcut — see
  [Nova](#nova-streaming-client).
- **Moonlight**: the `flathub` remote configured, and sudo (system flatpak) —
  see [Moonlight](#moonlight-streaming-client).

## Quick start

On the Steam Machine, from the kit directory (see [Get the kit](#get-the-kit)):

```bash
./install.sh           # install everything (asks for confirmation)
./install.sh -y        # no confirmation
./install.sh --dry-run # print what would be done, write nothing
```

From your PC, over SSH:

```bash
./install.sh --target deck@steam-machine -y
```

`--target` rsyncs the repo to a temporary directory on the target and runs
`install.sh` **there** over ssh (no one-off commands sent one by one); the
temporary directory is removed afterwards.

## Usage

### install.sh options

| Flag | Effect |
|---|---|
| `-y`, `--yes` | no confirmation prompt |
| `--dry-run` | print actions without writing anything |
| `--no-decky` | kit files only, skip Decky and plugins |
| `--nova` | also install Nova (opt-in) |
| `--moonlight` | also install Moonlight (opt-in) |
| `--target USER@HOST` | deploy and run on a remote machine over SSH |

### Plugins

`config/plugins.list` format: `<owner/repo>|<on|off>|<description>` (`#` = comment).

| Plugin | State | Note |
|---|---|---|
| `xXJSONDeruloXx/Decky-Framegen` | `on` | frame generation overlay (OptiScaler) |
| `morwy/hltb-for-deck` | `on` | HowLongToBeat integration |

Install a plugin manually:

```bash
./scripts/install_plugin.sh owner/repo          # latest GitHub release zip
./scripts/install_plugin.sh --force owner/repo  # reinstall
```

When a release publishes several zips, the asset whose name contains the repo name
(case-insensitive) is preferred, otherwise the first zip. Installs are atomic
(staging + `mv`): an interruption never leaves a half-copied plugin. Set
`GITHUB_TOKEN` to raise the GitHub API rate limit (passed to curl via stdin, never
in process arguments).

### Nova (streaming client)

Opt-in: `./install.sh --nova`, or step by step:

```bash
./scripts/install_nova.sh                       # latest stable
NOVA_VERSION=1.5.0.1 ./scripts/install_nova.sh  # pinned release (with or without "v")
./scripts/install_nova.sh --force               # reinstall
./scripts/register_nova_shortcut.sh             # Steam shortcut (Steam closed!)
./scripts/register_nova_shortcut.sh --force     # re-register
```

- The bundle `Nova-Linux-x86_64-alpha.flatpak` and its `.sha256` come from the same
  GitHub release; **the checksum is verified before installing** — a mismatch aborts.
- System-wide flatpak (`sudo flatpak install --system`); the KDE runtime is fetched
  from flathub when missing.
- The Steam shortcut uses **Nova's official mechanism**
  (`flatpak run com.papi_ux.Nova --register-steam-shortcut`) — the kit never edits
  the binary `shortcuts.vdf` itself. The script refuses to run while Steam is
  detected, backs up `shortcuts.vdf` first (single fixed-name backup), and skips
  when the shortcut is already present.
- **Gaming Mode: closing Steam is not enough** — `steamos-manager` relaunches it
  automatically. Switch to Desktop Mode first (`steamosctl switch-to-desktop-mode`,
  or Steam menu → Power → Switch to Desktop), close Steam (`steam -shutdown`),
  register, then switch back (`steamosctl switch-to-game-mode`). Over SSH the
  script assumes `DISPLAY=:0` and the per-user runtime directory (verified on a
  real target); if no graphical session can be determined it refuses with
  instructions instead of pretending.
- Once registered, Nova appears in Gaming Mode as a non-Steam game and launches
  **with the controller**. For the right trackpad as a pointer: game page →
  controller icon → **Right Trackpad Behavior → As Mouse** (Nova guide).

### Moonlight (streaming client)

Opt-in: `./install.sh --moonlight`, or directly:

```bash
./scripts/install_moonlight.sh           # latest from flathub
./scripts/install_moonlight.sh --force   # reinstall
```

- Installs [Moonlight](https://moonlight-stream.org) (`com.moonlight_stream.Moonlight`)
  as a **system flatpak from flathub** (`sudo flatpak install --system`). No
  bundle download, no checksum to manage: flathub signs its own refs. The
  freedesktop runtime is fetched automatically when missing.
- Idempotent: already installed → skip (unless `--force`). Without passwordless
  sudo or a terminal, the install is skipped with a warning (exit code 2).
- **No automatic Steam shortcut**: unlike Nova, Moonlight has no official
  registration mechanism, and the kit never edits the binary `shortcuts.vdf`.
  To launch Moonlight from Gaming Mode, add it once in Steam:
  **Games → Add a Non-Steam Game** → pick Moonlight in the applications list.

## Verify

```bash
/opt/steamos-essentials-kit/scripts/check.sh         # or ~/.local/share/... depending on install
/opt/steamos-essentials-kit/scripts/check.sh --nova  # include Nova checks
/opt/steamos-essentials-kit/scripts/check.sh --moonlight  # include Moonlight checks
echo $?                                               # 0 = all green
```

Full test protocol: install → `check.sh --nova` all green → in Gaming Mode, Decky
shows its plugins and Nova launches with the controller → re-run `install.sh`
(no-op) → `uninstall.sh --purge-decky --purge-nova` returns to the initial state
(except the Nova shortcut, see below) and `check.sh --nova` fails as expected.

## Uninstall

- `./uninstall.sh` — removes the kit files and the plugins it installed. Decky
  Loader and Nova are **kept**.
- `./uninstall.sh --purge-decky` — also removes Decky Loader (`~/homebrew`,
  `plugin_loader` service). Root-owned files that can't be removed without root
  are listed with the manual commands to finish.
- `./uninstall.sh --purge-nova` — also removes the Nova system flatpak. **The
  Steam shortcut is kept** (see Limitations); remove it in Steam: right-click
  Nova → Manage → Remove non-Steam game.
- `./uninstall.sh --purge-moonlight` — also removes the Moonlight system flatpak.

All flags also work with `--target USER@HOST`.

## Limitations

- **Decky installer: TOFU.** Downloaded over HTTPS from the mutable
  `releases/latest` URL of the official repo into a `mktemp` file before
  execution; **no sha256 pin** (unlike Nova). A compromise of that repo would
  compromise the install. Any download or execution failure is loud and blocking.
- **Decky installer needs root** (re-execs via `sudo`, writes
  `/etc/systemd/system/plugin_loader.service`). Without passwordless sudo or a
  terminal, Decky is **skipped with a warning** (kit files and plugins are still
  installed); re-run after configuring sudo.
- **SteamOS updates** can break Decky — re-run `./install.sh` (idempotent).
- **`plugin_loader` restart** is a system service and may need root; the kit then
  prints the manual `sudo systemctl restart plugin_loader` command.
- **Nova shortcut registration needs a graphical session** (it's a GUI app). Over
  SSH the script assumes `DISPLAY=:0` + the user runtime dir when unset (override:
  `STEAMOS_KIT_XDG_RUNTIME_DIR`); if it still fails (exotic gamescope/Wayland
  setups), run `scripts/register_nova_shortcut.sh` from a Desktop Mode terminal
  with Steam closed.
- **Nova shortcut survives `--purge-nova`**: `shortcuts.vdf` is owned by Steam and
  edited by Nova itself; the kit never modifies it directly.
- **Moonlight has no automatic Steam shortcut** (no official mechanism): the kit
  only installs the flatpak; add the shortcut once in Steam (see above).
- The Decky version shown by `check.sh` is informational; "unknown" is not a
  failure.
- Out of scope: wake-on-LAN/Bluetooth/S3, controller→Steam-account binding
  (`decky-padkey`, separate repo).

## Development

Contributions are welcome: see
[CONTRIBUTING.md](https://github.com/seguinGregory/steamos-essentials-kit/blob/main/CONTRIBUTING.md).
The test suite is fully mocked — **no Steam Machine required** to develop and
test.

```bash
bats tests/            # 100% local: mocked curl/sudo/systemctl/ssh/rsync/flatpak/pgrep, zero network
shellcheck -x -P . install.sh uninstall.sh lib/*.sh scripts/*.sh
```

Environment overrides for advanced use and tests: `STEAMOS_KIT_OPT_DIR`,
`HOMEBREW_DIR`, `DECKY_INSTALLER_URL`, `NOVA_VERSION`,
`NOVA_REPO`/`NOVA_ASSET`/`NOVA_APP_ID`/`NOVA_RUNTIME`,
`MOONLIGHT_APP_ID`/`MOONLIGHT_REMOTE`, `STEAM_USERDATA_DIR`,
`STEAMOS_KIT_XDG_RUNTIME_DIR`, `DRY_RUN=1`/`ASSUME_YES=1`. Test knobs are
documented in `tests/test_helper.bash`.

## Privacy

No personal data in the repo: no SSH hosts, IPs, MACs or Steam accounts. Examples
use placeholders (`deck@steam-machine`).

## License

[MIT](LICENSE). Third-party components installed by the kit (Decky Loader, Nova,
plugins) keep their own licenses.
