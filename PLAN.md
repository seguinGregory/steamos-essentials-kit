# PLAN — steamos-essentials-kit

## Objectif
Kit d'installation d'une SteamOS 3.x HTPC « console » : Decky Loader + plugins
+ client de streaming Nova (raccourci Steam lançable à la manette).
Install unique, idempotent, pilotable en SSH, publiable (zéro donnée perso).

## Hors scope
- Tout le wake (veille S3, wake-on-Bluetooth, Wake-on-LAN, réveil USB, dongle Xbox) — on vera plus tard si besoin
- La logique de binding manette → compte Steam (dans `decky-padkey`, phase ultérieure)
- Polaris (abandonné)
- Publication au Decky Store (PR database, plus tard)

## Arborescence
```
steamos-essentials-kit/
├── README.md, PLAN.md, LICENSE, .gitignore
├── install.sh / uninstall.sh
├── lib/          (common.sh, decky.sh, nova.sh)
├── config/
│   └── plugins.list                  (défauts : SteamGridDB, Decky-Framegen, hltb-for-deck, TabMaster)
├── scripts/     (install_plugin.sh, install_nova.sh, register_nova_shortcut.sh,
│                 check.sh → /opt/steamos-essentials-kit/)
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
- `NOVA_VERSION` : pin une release Nova exacte (avec ou sans `v` initial, ex. `1.5.0.1`) ;
  défaut : dernière stable via l'API GitHub
- `NOVA_REPO` / `NOVA_ASSET` / `NOVA_APP_ID` / `NOVA_RUNTIME` : surcharges des
constantes Nova (défauts : `papi-ux/nova`, `Nova-Linux-x86_64-alpha.flatpak`,
  `com.papi_ux.Nova`, `org.kde.Platform//6.10`)
- `STEAM_USERDATA_DIR` : userdata Steam lu pour `shortcuts.vdf`
  (défaut `~/.local/share/Steam/userdata`)
- `STEAMOS_KIT_XDG_RUNTIME_DIR` : répertoire runtime utilisateur utilisé par
  `register_nova_shortcut.sh` pour deviner la session graphique en SSH
  (défaut `/run/user/<uid>`)

## Phases
1. Init repo + `install.sh`/`uninstall.sh` core (preflight SteamOS + SSH, flags, dry-run, idempotence, mode `--target`)
2. Decky Loader + `plugins.list` + `scripts/install_plugin.sh` + restart plugin_loader
3. `check.sh` + protocole de test SSH dans le README
4. Revue « publiable » : grep ne trouve aucun host/MAC/compte réel
5. Client de streaming Nova : `scripts/install_nova.sh` (flatpak system, sha256
   vérifié avant install, `NOVA_VERSION` pinnable) +
   `scripts/register_nova_shortcut.sh` (voie officielle
   `flatpak run com.papi_ux.Nova --register-steam-shortcut`, Steam fermé,
   backup de `shortcuts.vdf` (nom fixe, dernier seulement), idempotent) +
   flags `--nova` (opt-in) / `--purge-nova` / `check.sh --nova` + tests bats
   mockés (flatpak, pgrep)

## Prérequis cible (SSH)

- `sshd` actif : `sudo systemctl enable --now sshd`
- sudo non-interactif : `passwd` setté + entrée sudoers, ou `deck ALL=(ALL) NOPASSWD:ALL` dans `/etc/sudoers.d/`
- Rootfs read-only : `sudo steamos-readonly disable` si le script doit écrire hors `~` (Decky s'installe dans `~`, pas besoin pour le cœur)
- Pour Nova : remote flathub configuré (`flatpak remotes` doit lister `flathub`)
  si le runtime `org.kde.Platform//6.10` n'est pas déjà installé, et Steam
  **fermé** au moment de l'enregistrement du raccourci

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
- Nova s'installe en **flatpak system** (`sudo flatpak install --system`), comme
  l'install Moonlight existante : sudo requis, disponible sur la cible.
- Le sha256 publié à côté du bundle est **vérifié avant l'install** (obligatoire,
  comme le guide officiel Nova) — contrairement à l'installateur Decky (TOFU assumé).
- Le raccourci Steam passe par la **voie officielle Nova**
  (`flatpak run com.papi_ux.Nova --register-steam-shortcut`, documenté « with
  Steam closed ») : on ne réimplémente PAS un éditeur binaire de shortcuts.vdf.
- `install.sh` n'installe Nova que sur **--nova** (opt-in, arbitrage
  utilisateur en review) ; `check.sh` ne vérifie Nova que sur `--nova` ;
  `uninstall.sh` le retire avec `--purge-nova` (flag séparé, comme
  `--purge-decky`).
- Limite assumée : `uninstall.sh --purge-nova` ne retire **pas** le raccourci
  Steam (fichier binaire édité par Steam/Nova seulement) ; l'utilisateur le
  supprime dans Steam s'il le souhaite.
- Limite assumée : `register_nova_shortcut.sh` exige une session graphique ;
  en SSH le script suppose `DISPLAY=:0` + runtime utilisateur si présents,
  sinon il refuse honnêtement avec l'instruction Desktop Mode (voir README).
