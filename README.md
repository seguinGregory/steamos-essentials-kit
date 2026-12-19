# steamos-essentials-kit

Installateur unique et idempotent pour une **Steam Machine custom sous SteamOS 3.x**
(PC HTPC) : Decky Loader + plugins + client de streaming **Nova** (raccourci Steam
lançable à la manette). Pilotable en SSH, publiable (zéro donnée perso).

- Plan détaillé : [PLAN.md](PLAN.md)
- Issues draftées : [docs/issues.md](docs/issues.md)

## Ce que fait le kit

1. **Preflight** : détecte SteamOS via `/etc/os-release`, vérifie `sshd` et `sudo -n`
   (avertissements non bloquants — voir « Limites »).
2. Installe les fichiers du kit dans `/opt/steamos-essentials-kit` (ou
   `~/.local/share/steamos-essentials-kit` si `/opt` n'est pas accessible sans root).
3. Installe **Decky Loader** via l'installer officiel
   (`SteamDeckHomebrew/decky-installer`).
4. Installe les plugins marqués `on` dans [config/plugins.list](config/plugins.list)
   (dernier zip de release GitHub → `~/homebrew/plugins/<nom>`), puis redémarre
   `plugin_loader` **uniquement si quelque chose a changé**.
5. Installe le client de streaming **Nova** (`com.papi_ux.Nova`) en flatpak
   **system** depuis les releases GitHub `papi-ux/nova`, **sha256 vérifié avant
   l'install**, puis enregistre son **raccourci Steam** via le mécanisme officiel
   de Nova (lançable à la manette depuis Gaming Mode). **Opt-in** : `--nova`.
6. `scripts/check.sh` vérifie l'installation (Decky actif, plugins présents,
   version) — et Nova installé + raccourci si `--nova` est passé.

Le kit n'écrit **que** dans `/opt/steamos-essentials-kit` (ou son fallback dans `~`),
dans `~` (`~/homebrew`, `~/.local/share/Steam`), et des fichiers **transitoires dans
`/tmp`** (déploiement `--target`, téléchargements) nettoyés après usage. Exceptions
documentées : **l'installateur officiel Decky**, exécuté via sudo, écrit l'unité
systemd `/etc/systemd/system/plugin_loader.service` ; **Nova** s'installe en flatpak
**system** via sudo (répertoire flatpak système) et écrit le raccourci Steam dans
`~/.local/share/Steam/userdata/*/config/shortcuts.vdf` (via Nova lui-même).
Il est **idempotent** : le relancer ne change rien.

## Prérequis cible (SSH)

- `sshd` actif : `sudo systemctl enable --now sshd`
- sudo : mot de passe setté (`passwd`). Pour un usage **non interactif** (--target,
  scripts), ajouter `deck ALL=(ALL) NOPASSWD:ALL` dans `/etc/sudoers.d/` — sinon
  l'installer Decky (qui demande root, voir « Limites ») sera sauté avec un avertissement.
- Rootfs read-only : l'installer officiel Decky écrit une unité systemd dans `/etc`
  → sur un SteamOS stock, lancer `sudo steamos-readonly disable` avant l'install Decky.
  Le cœur du kit (fichiers + plugins dans `~`) n'en a pas besoin.
- Pour **Nova** : sudo (flatpak **system**), remote `flathub` configuré si le runtime
  `org.kde.Platform//6.10` n'est pas déjà installé, et **Steam fermé** au moment de
  l'enregistrement du raccourci.

## Usage

### Local (sur la Steam Machine)

```bash
./install.sh            # tout installer (confirmation demandée)
./install.sh -y         # sans confirmation
./install.sh --dry-run  # voir sans écrire
./install.sh --no-decky # fichiers du kit uniquement (sans Decky ni plugins)
./install.sh --nova      # aussi le client Nova (flatpak + raccourci Steam)
./uninstall.sh [--purge-decky] [--purge-nova]
```

### Remote (depuis ton PC, via SSH)

```bash
./install.sh --target deck@steam-machine -y
./uninstall.sh --target deck@steam-machine --purge-decky
```

`--target` fait un `rsync` du repo vers un répertoire temporaire sur la cible,
puis exécute `./install.sh` **sur la cible** via `ssh` (le code s'exécute là-bas,
pas de commandes unitaires envoyées une par une). Le répertoire temporaire est
supprimé ensuite. Nécessite `ssh` et `rsync` sur la machine locale.

### Plugins

Format de `config/plugins.list` : `owner/repo|on|off|description` (`#` = commentaire).

| Plugin | État | Note |
|---|---|---|
| `xXJSONDeruloXx/Decky-Framegen` | `on` | overlay frame generation (OptiScaler) |
| `morwy/hltb-for-deck` | `on` | intégration HowLongToBeat |
| `SteamGridDB/decky-steamgriddb` | `off` | pas de zip de release GitHub → installer depuis le Decky store |
| `EmuDeck/TabMaster` | `off` | pas de zip de release GitHub → builder depuis les sources |

Ajouter un plugin à la main :

```bash
./scripts/install_plugin.sh owner/repo          # dernier zip de release GitHub
./scripts/install_plugin.sh --force owner/repo  # réinstaller
```

Sélection d'asset : si une release publie plusieurs zips, celui dont le nom
contient le nom du repo (casse ignorée) est préféré, sinon le premier zip.
`GITHUB_TOKEN` peut être défini pour augmenter la limite de l'API GitHub — il est
passé à curl via stdin, jamais dans les arguments du processus. L'installation
est atomique (staging dans `~/homebrew/plugins` puis `mv`) : une interruption ne
laisse pas de plugin à moitié copié.

### Nova (client de streaming)

Nova est **opt-in** : `./install.sh --nova` l'installe (sinon le kit
s'installe sans Nova) :

```bash
./scripts/install_nova.sh                    # dernière stable (API GitHub)
NOVA_VERSION=1.5.0.1 ./scripts/install_nova.sh   # release épinglée (avec ou sans "v")
./scripts/install_nova.sh --force            # réinstaller
./scripts/register_nova_shortcut.sh          # raccourci Steam (Steam fermé !)
./scripts/register_nova_shortcut.sh --force  # ré-enregistrer (migre un ancien raccourci)
```

- Source : releases GitHub `papi-ux/nova`, asset `Nova-Linux-x86_64-alpha.flatpak`
  + `.sha256` publié à côté. **Le sha256 est vérifié avant l'install** — un
  mismatch refuse l'installation (contrairement à l'installateur Decky, TOFU assumé).
- Install en flatpak **system** (`sudo flatpak install --system`) : sudo requis.
  Si le runtime `org.kde.Platform//6.10` manque, flatpak le récupère sur flathub
  automatiquement ; sans remote flathub, le script s'arrête avec la commande à passer.
- Idempotent : `com.papi_ux.Nova` déjà installé → skip (sauf `--force`).
- Le **raccourci Steam** passe par la voie officielle de Nova
  (`flatpak run com.papi_ux.Nova --register-steam-shortcut`, documenté « with Steam
  closed ») : le kit ne réimplémente **pas** un éditeur binaire de `shortcuts.vdf`.
  Le script **refuse de tourner si Steam est détecté** (pgrep : steam,
  steamwebhelper, reaper, steam.sh), **backup** chaque `shortcuts.vdf` en
  `shortcuts.vdf.bak-steamos-kit` (nom fixe, écrasé à chaque passage — seul le
  dernier backup est conservé) avant l'opération, et **skip** si le raccourci
  Nova est déjà présent (détection grep sur l'app-id `com.papi_ux.Nova` dans le
  fichier binaire — pas sur le nom « Nova », qui matcherait Supernova & co).
- **Gaming Mode : fermer Steam ne suffit pas.** `steamos-manager` relance
  automatiquement le client Steam en Gaming Mode (constaté sur SteamOS 3).
  Pour enregistrer le raccourci, bascule d'abord en **Desktop Mode** :
  `steamosctl switch-to-desktop-mode` (ou menu Steam → Power → Switch to
  Desktop), ferme Steam (`steam -shutdown`), lance le register, puis reviens
  avec `steamosctl switch-to-game-mode`. Validé en SSH : le register fonctionne
  avec `DISPLAY=:0` et `XDG_RUNTIME_DIR=/run/user/<uid>` positionnés par le script.
- Une fois enregistré, Nova apparaît dans Steam Gaming Mode comme un jeu non-Steam
  et se lance **à la manette**. Pour le trackpad droit en pointeur : page du jeu dans
  Steam → icône manette → **Right Trackpad Behavior → As Mouse** (guide Nova).
- Fichiers concernés : `~/.local/share/Steam/userdata/*/config/shortcuts.vdf`
  (surchargable via `STEAM_USERDATA_DIR`).

## Diagnostic et protocole de test

```bash
/opt/steamos-essentials-kit/scripts/check.sh           # ou ~/.local/share/... selon l'install
/opt/steamos-essentials-kit/scripts/check.sh --nova      # inclut les checks Nova
echo $?                                                # 0 = tout vert, non-zéro sinon
```

`check.sh` vérifie : Decky installé, service `plugin_loader` actif, version Decky
(informatif), plugins `on` présents, **Nova installé** (flatpak system
`com.papi_ux.Nova`) et **raccourci Steam Nova présent** (uniquement avec `--nova`,
Nova étant opt-in).
Protocole de test complet :

1. `./install.sh -y --nova` sur la cible (ou `--target ...` depuis le PC).
2. `check.sh --nova` → exit 0, tout vert.
3. Dans le client Steam (Gaming Mode) : Decky visible, plugins listés dans Decky,
   **Nova présent et lançable à la manette**.
4. Rejouer `./install.sh -y --nova` → no-op (aucun changement, pas de restart).
5. `./uninstall.sh --purge-decky --purge-nova` → retour à l'état initial
   (sauf le raccourci Steam Nova, voir « Limites »), puis `check.sh --nova` → KO attendu.

## Désinstallation

- `./uninstall.sh` : supprime les fichiers du kit et les plugins marqués `on`
  (ceux que le kit a installés). Decky Loader et Nova sont **conservés**.
- `./uninstall.sh --purge-decky` : supprime aussi Decky Loader (`~/homebrew`,
  service `plugin_loader`). Les fichiers root-owned qu'on ne peut pas supprimer
  sans root sont listés avec les commandes manuelles pour finir le purge.
- `./uninstall.sh --purge-nova` : supprime aussi le flatpak system Nova
  (`sudo flatpak uninstall --system com.papi_ux.Nova`). **Le raccourci Steam
  n'est pas retiré** (voir « Limites »).

## Limites

- **TOFU assumé pour l'installateur Decky** : il est téléchargé depuis l'URL mutable
  `releases/latest` du dépôt officiel `SteamDeckHomebrew/decky-installer`, en HTTPS,
  vers un fichier `mktemp` (mode 0600) avant exécution. **Pas de pin sha256** : une
  compromission de ce dépôt compromettrait l'install. Tout échec de téléchargement
  ou d'exécution est bloquant (le script s'arrête avec une erreur explicite).
- **L'installer officiel Decky demande root** : il se relance via `sudo` et écrit
  `/etc/systemd/system/plugin_loader.service`. Sans sudo non-interactif ni terminal,
  `install.sh` **saute l'install Decky avec un avertissement** (les fichiers du kit
  et les plugins dans `~` sont quand même installés) ; relancer `./install.sh` après
  avoir configuré sudo est idempotent. Le preflight affiche cet avertissement sans
  prétendre que sudo marchera.
- **Mises à jour SteamOS** pouvant casser Decky → relancer `./install.sh` (idempotent).
- Plugins sans zip de release GitHub (SteamGridDB, TabMaster) : marqués `off` par
  défaut, à installer via le Decky store ; `install_plugin.sh` échoue proprement
  (« no .zip asset ») si on les force.
- Le restart de `plugin_loader` (service **système**) peut demander root ; le kit
  affiche alors la commande manuelle `sudo systemctl restart plugin_loader`.
- La version Decky affichée par `check.sh` est informative (lecture de
  `~/homebrew/services/.loader.version`) ; « unknown » n'est pas un échec.
- **Nova — session graphique requise pour le raccourci** : `flatpak run
  com.papi_ux.Nova --register-steam-shortcut` est une application graphique. En
  SSH, `DISPLAY`/`XDG_RUNTIME_DIR` sont généralement absents : le script suppose
  alors `DISPLAY=:0` avec le runtime utilisateur (`/run/user/<uid>`, surchargeable
  via `STEAMOS_KIT_XDG_RUNTIME_DIR`) **si ce répertoire existe**, et affiche un
  avertissement. **Si aucune session locale ne peut être devinée, le script refuse
  honnêtement** avec l'instruction de le lancer depuis un terminal en Desktop Mode —
  il ne prétend pas que ça marche. Si `flatpak run` échoue malgré tout (session
  gamescope particulière, Wayland sans XWayland sur `:0`, etc.), même instruction :
  lancer `scripts/register_nova_shortcut.sh` depuis un terminal du Desktop Mode,
  Steam fermé. C'est la limite connue principale de cette feature.
- **Nova — Steam doit être fermé** pendant l'enregistrement du raccourci : Steam
  réécrit `shortcuts.vdf` à sa sortie et écraserait le changement. Le script
  détecte Steam (pgrep) et refuse ; `install.sh`, lui, **avertit sans échouer**
  et invite à relancer `scripts/register_nova_shortcut.sh` plus tard.
- **Nova — le raccourci Steam survit à `--purge-nova`** : `shortcuts.vdf` est un
  fichier binaire possédé par Steam, édité par Nova lui-même ; le kit ne le modifie
  jamais directement. Pour retirer le raccourci : clic droit sur Nova dans Steam →
  Gérer → Retirer le jeu non-Steam (ou relancer l'enregistrement avec `--force`
  pour migrer un ancien raccourci en conservant app ID, artwork et personnalisations).
- **Nova — sudo requis** (flatpak system) : sans sudo non-interactif ni terminal,
  `install_nova.sh` **saute l'install avec un avertissement** (code de sortie 2,
  comme Decky) ; `install.sh --nova` affiche alors l'avertissement **sudo** (pas
  la piste « fermer Steam ») ; relancer après avoir configuré sudo est idempotent.
- **Nova — runtime KDE** : le bundle exige `org.kde.Platform//6.10` ; flatpak le
  récupère sur flathub si le remote est configuré, sinon le script s'arrête avec
  la commande `flatpak remote-add --if-not-exists flathub ...` à passer.
- Hors scope : tout le wake (S3/BT/WoL/USB), `decky-padkey` (phase ultérieure).

## Développement

```bash
bats tests/        # suite de tests (mocks curl/sudo/systemctl/ssh/rsync/flatpak/pgrep, zéro réseau)
shellcheck -x -P . install.sh uninstall.sh lib/*.sh scripts/*.sh
```

Les tests sont 100 % locaux : `HOME`, répertoire d'install, userdata Steam et
binaires système sont mockés ; aucune cible réelle n'est contactée. Les mocks
flatpak/pgrep sont pilotables (`MOCK_FLATPAK_*`, `MOCK_STEAM_RUNNING`,
`MOCK_NOVA_SHA256` — voir l'en-tête de `tests/test_helper.bash`).

## Publiable

Aucune donnée perso commitée : pas de host SSH, pas d'IP, pas de MAC, pas de compte
Steam. Les exemples utilisent des placeholders (`deck@steam-machine`).
