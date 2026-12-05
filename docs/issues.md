# Issues draftées — steamos-essentials-kit

Ordre = dépendances. Labels suggérés entre parenthèses.

## #1 — Init repo + install.sh/uninstall.sh core (chore, install)
Preflight SteamOS (`/etc/os-release`), `lib/common.sh` (log + `run` honorant `--dry-run`),
flags `-y/--dry-run/--no-decky/--no-wake/--no-padkey/--bt-id VID:PID/--plugin-source`,
idempotent, écrit uniquement dans `/etc`, `/opt/steamos-essentials-kit`, `~`.
`uninstall.sh` inverse (+ `--purge-decky`).
**AC** : 2 runs consécutifs = no-op ; `--dry-run` n'écrit rien ; uninstall restaure l'état initial.

## #2 — Decky Loader + plugins du kit (decky)
Install via l'installer officiel decky-installer, `config/plugins.list`
(format `repo|on/off|description` ; défauts : SteamGridDB-Decky-Plugin,
artttt/Decky-Framegen, morwy/hltb-for-deck, EmuDeck/TabMaster),
`scripts/install_plugin.sh` (dernier zip de release GitHub → `~/homebrew/plugins/<nom>`),
restart `plugin_loader`.
**AC** : après install, les plugins du kit apparaissent dans Decky.

## #3 — Veille S3 + wake-on-Bluetooth (veille, wake)
`system/99-steamos-essentials-sleep.conf` (`SuspendState=mem` — seul état réveillable
par manette) ; détection des adaptateurs btusb via `/sys/bus/usb/devices/*/driver` ;
génération de `/etc/udev/rules.d/99-steamos-essentials-wake.rules`
(`DRIVER=="btusb"` + ids explicites, `power/wakeup=enabled`, `power/control=on`) ;
application immédiate + `udevadm control --reload-rules` ; `--bt-id` pour adaptateurs
externes.
**AC** : `power/wakeup` = enabled ; test SSH : `systemctl suspend` → bouton Xbox →
resume confirmé par `journalctl -b -k | grep -i wake`. Fallback documenté : dongle
Xbox 2.4 GHz / WoL.

## #4 — Installation du plugin decky-padkey depuis son zip de release (decky, padkey)
`config/essentials.conf` (`PADKEY_PLUGIN_SOURCE` = URL
`.../decky-padkey/releases/latest/download/padkey.zip`, version pinnable),
flag `--plugin-source <path|url>` pour le dev local ; install dans
`~/homebrew/plugins/padkey` + restart `plugin_loader`.
**AC** : « Padkey » apparaît dans Decky après install ; `--plugin-source` local fonctionne.

## #5 — Diagnostic SSH : check.sh + wake-source.sh (test)
`scripts/check.sh` installé dans `/opt/steamos-essentials-kit/` : decky actif, plugins
installés, règle udev présente, flags sysfs, padkey installé, dernières sources de
réveil — exit non-zéro si KO. `scripts/wake-source.sh` : `/proc/acpi/wakeup`, flags
btusb, dernières lignes noyau de réveil.
**AC** : `check.sh` exit 0 sur la machine cible.

## #6 — README publiable + protocole de test + limites (docs)
Prérequis BIOS (ErP off, USB wake S3 on), usage, protocole de test SSH (check →
suspend → bouton Xbox → journalctl → reconnexion → bon compte via Padkey), limites
(wake BT dépend du chipset/carte mère ; updates SteamOS cassent Decky → relancer
`install.sh`), revue « repo public » : aucun host/MAC/compte en dur.
**AC** : `grep -riE 'ssh|:[0-9a-f]{2}(:[0-9a-f]{2}){5}'` sur le repo ne sort rien de perso.
