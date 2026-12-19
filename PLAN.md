# PLAN — steamos-essentials-kit

## Objectif
Kit d'installation d'une SteamOS 3.x HTPC « console » : Decky Loader + plugins.
Install unique, idempotent, pilotable en SSH, publiable (zéro donnée perso).

## Hors scope
- Tout le wake (veille S3, wake-on-Bluetooth, Wake-on-LAN, réveil USB, dongle Xbox) — on vera plus tard si besoin
- La logique de binding manette → compte Steam (dans `decky-padkey`, phase ultérieure)
- Nova/Polaris (abandonné)
- Publication au Decky Store (PR database, plus tard)

## Arborescence
```
steamos-essentials-kit/
├── README.md, PLAN.md, LICENSE, .gitignore
├── install.sh / uninstall.sh
├── lib/          (common.sh, decky.sh)
├── config/
│   └── plugins.list                  (défauts : SteamGridDB, Decky-Framegen, hltb-for-deck, TabMaster)
├── scripts/     (install_plugin.sh, check.sh → /opt/steamos-essentials-kit/)
├── tests/       (bats : tests/*.bats, test_helper.bash + mocks pilotables, fixtures/)
└── docs/issues.md
```

## Surcharge d'environnement (tests & usage avancé)

- `STEAMOS_KIT_OPT_DIR` : répertoire d'install du kit (défaut `/opt/steamos-essentials-kit`, fallback `~/.local/share/steamos-essentials-kit`)
- `OS_RELEASE_FILE` : fichier os-release lu par le preflight (défaut `/etc/os-release`)
- `HOMEBREW_DIR` : racine Decky (défaut `~/homebrew`)
- `DECKY_INSTALLER_URL` : URL de l'installateur Decky (défaut : release latest du repo officiel)
- `GITHUB_TOKEN` : token GitHub optionnel pour `install_plugin.sh` (passé à curl via stdin, jamais en argv)
- `DRY_RUN=1` / `ASSUME_YES=1` : équivalents environnement de `--dry-run` / `-y`
- `STEAMOS_KIT_NO_JQ=1` : force le fallback grep de `install_plugin.sh` (sans jq)
- `scripts/install_plugin.sh --force <owner/repo>` : réinstalle un plugin déjà présent

## Phases
1. Init repo + `install.sh`/`uninstall.sh` core (preflight SteamOS + SSH, flags, dry-run, idempotence, mode `--target`)
2. Decky Loader + `plugins.list` + `scripts/install_plugin.sh` + restart plugin_loader
3. `check.sh` + protocole de test SSH dans le README
4. Revue « publiable » : grep ne trouve aucun host/MAC/compte réel

## Prérequis cible (SSH)

- `sshd` actif : `sudo systemctl enable --now sshd`
- sudo non-interactif : `passwd` setté + entrée sudoers, ou `deck ALL=(ALL) NOPASSWD:ALL` dans `/etc/sudoers.d/`
- Rootfs read-only : `sudo steamos-readonly disable` si le script doit écrire hors `~` (Decky s'installe dans `~`, pas besoin pour le cœur)

## Modes d'installation

- **Local** : copier le repo sur la cible, `./install.sh`
- **Remote** : `./install.sh --target deck@steam-machine` (auto-rsync + ssh, le code s'exécute sur la cible)

## Protocole de test SSH

`check.sh` tout vert → Decky visible dans le client → plugins listés dans Decky.

## Décisions actées

- Decky s'installe dans `~` (homebrew), pas besoin de root pour le cœur.
- Mises à jour SteamOS pouvant casser Decky → `install.sh` idempotent à relancer.
- Pas de wake : hors scope.
- decky-padkey : phase ultérieure, gérée dans son repo dédié.
