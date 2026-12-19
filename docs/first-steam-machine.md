# First time on a Steam Machine?

This guide covers the one-time steps before running the kit: installing
SteamOS itself (out of scope for the kit) and preparing the machine. Once
done, follow the [README Quick start](../README.md#quick-start).

## Installing SteamOS itself

Installing the OS is a separate, one-time step — the kit only configures a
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

## Preparing the machine

Do this once, on the machine itself, before installing anything. SSH lets
you run the installer from your PC instead of typing everything on the
machine — steps 4 and 5 are only needed for that.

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
   See the README → Requirements for why, and Limitations for what happens
   after a reboot or a SteamOS update.

For unattended `--target` runs, also configure passwordless sudo — see the
README → Requirements.
