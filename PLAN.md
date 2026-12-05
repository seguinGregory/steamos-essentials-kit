# PLAN — steamos-essentials-kit

## Objectif
Kit d'installation d'une SteamOS 3.x HTPC « console » : veille S3 réveillée par la
manette Bluetooth, Decky + plugins, et le plugin decky-padkey pour le binding
manette → compte Steam. Install unique, idempotent, publiable (zéro donnée perso).

## Hors scope
- Nova/Polaris (abandonné)
- La logique de binding elle-même (dans `decky-padkey`)
- Publication au Decky Store (PR database, plus tard)

## Arborescence
```
steamos-essentials-kit/
├── README.md, PLAN.md, LICENSE, .gitignore
├── install.sh / uninstall.sh
├── lib/          (common.sh, decky.sh, wake.sh)
├── config/
│   ├── plugins.list                  (défauts : SteamGridDB, Decky-Framegen, hltb-for-deck, TabMaster)
│   └── essentials.conf.example       (PADKEY_PLUGIN_SOURCE = URL release decky-padkey)
├── system/
│   ├── 99-steamos-essentials-wake.rules    (template ; ids générés à l'install)
│   └── 99-steamos-essentials-sleep.conf    (SuspendState=mem)
├── scripts/     (install_plugin.sh, check.sh, wake-source.sh → /opt/steamos-essentials-kit/)
└── docs/issues.md
```

## Phases
1. Init repo + `install.sh`/`uninstall.sh` core (preflight SteamOS, flags, dry-run, idempotence)
2. Decky Loader + `plugins.list` + `scripts/install_plugin.sh` + restart plugin_loader
3. Veille S3 + wake-on-BT : détection btusb, règle udev générée, sleep.conf, apply immédiat
4. Install de `decky-padkey` depuis l'URL du zip de release (`essentials.conf`, pinnable,
   `--plugin-source` pour du local)
5. `check.sh` + `wake-source.sh` + protocole de test SSH dans le README
6. Revue « publiable » : grep ne trouve aucun host/MAC/compte réel

## Protocole de test SSH

`check.sh` tout vert → `systemctl suspend` → bouton Xbox → resume → `journalctl -b -k |
grep -i wake` confirme l'adaptateur BT → reconnexion SSH → padkey a switché le bon
compte (visible dans Decky → Padkey).

## Décisions actées
- decky-padkey s'installe **zip from URL** (release GitHub), pas via le store pour l'instant.
- Cible d'écriture : `/etc`, `/opt/steamos-essentials-kit`, `~` uniquement (SteamOS read-only).
- Mises à jour SteamOS pouvant casser Decky → `install.sh` idempotent à relancer.
