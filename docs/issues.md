# Issues draftées — steamos-essentials-kit

Ordre = dépendances. Labels suggérés entre parenthèses.

## #1 — Init repo + install.sh/uninstall.sh core (chore, install)
Preflight SteamOS (`/etc/os-release`) + prérequis SSH (sudo non-interactif, sshd),
`lib/common.sh` (log + `run` honorant `--dry-run`),
flags `-y/--dry-run/--no-decky/--target user@host`,
idempotent, écrit uniquement dans `/opt/steamos-essentials-kit`, `~`.
`uninstall.sh` inverse (+ `--purge-decky`).
**AC** : 2 runs consécutifs = no-op ; `--dry-run` n'écrit rien ; uninstall restaure l'état initial ;
`--target` déploie (rsync) et exécute sur la cible via ssh.

## #2 — Decky Loader + plugins du kit (decky)
Install via l'installer officiel decky-installer, `config/plugins.list`
(format `repo|on/off|description` ; défauts : SteamGridDB-Decky-Plugin,
artttt/Decky-Framegen, morwy/hltb-for-deck, EmuDeck/TabMaster),
`scripts/install_plugin.sh` (dernier zip de release GitHub → `~/homebrew/plugins/<nom>`),
restart `plugin_loader`.
**AC** : après install, les plugins du kit apparaissent dans Decky.

## #3 — Diagnostic SSH : check.sh (test)
`scripts/check.sh` installé dans `/opt/steamos-essentials-kit/` : decky actif, plugins
installés, version decky — exit non-zéro si KO.
**AC** : `check.sh` exit 0 sur la machine cible.

## #4 — README publiable + protocole de test + limites (docs)
Prérequis SSH (sshd, sudo), usage (local + `--target`), protocole de test, limites
(updates SteamOS cassent Decky → relancer `install.sh`), revue « repo public » :
aucun host/MAC/compte en dur.
**AC** : `grep -riE 'ssh|:[0-9a-f]{2}(:[0-9a-f]{2}){5}'` sur le repo ne sort rien de perso.
